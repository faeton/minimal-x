import Foundation

/// A count-only macOS notification alert triggered when X's unread count increases.
public struct NotificationAlertEvent: Equatable, Sendable {
    public let addedCount: Int
    public let totalCount: Int
    public let isLowerBound: Bool

    public init(addedCount: Int, totalCount: Int, isLowerBound: Bool = false) {
        self.addedCount = addedCount
        self.totalCount = totalCount
        self.isLowerBound = isLowerBound
    }

    public var title: String {
        addedCount == 1 ? "New Notification" : "New Notifications"
    }

    public var body: String {
        addedCount == 1 ? "1 new notification" : "\(addedCount) new notifications"
    }
}

/// Aggregated unread state across all open columns and windows.
public struct UnreadTitlesSummary: Equatable, Sendable {
    public let hasLoadedTitle: Bool
    public let unread: XUnreadCount?

    public init(hasLoadedTitle: Bool, unread: XUnreadCount?) {
        self.hasLoadedTitle = hasLoadedTitle
        self.unread = unread
    }

    public var dockBadgeLabel: String? {
        unread?.badgeText
    }
}

/// Pure state machine that turns unread-count changes into alert triggers without firing on launch hydration.
public struct NotificationAlertTracker: Sendable {
    /// Window after the first title observation during which initial X hydration settles without alerting.
    public static let defaultStartupGrace: TimeInterval = 6.0

    public let startupGrace: TimeInterval
    private var startedAt: Date?
    public private(set) var lastKnownCount: Int?

    public init(startupGrace: TimeInterval = defaultStartupGrace) {
        self.startupGrace = max(0, startupGrace)
    }

    /// Combines page titles from every open column, taking the highest unread count so multi-column
    /// timing skew never produces duplicate alerts or transient zero drops.
    public static func aggregateUnread(from titles: [String?]) -> UnreadTitlesSummary {
        var hasLoadedTitle = false
        var best: XUnreadCount?

        for raw in titles {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else {
                continue
            }
            hasLoadedTitle = true
            guard let parsed = XPageTitle.unreadCount(fromTitle: trimmed) else { continue }
            if let current = best {
                if parsed.value > current.value || (parsed.value == current.value && parsed.isLowerBound && !current.isLowerBound) {
                    best = parsed
                }
            } else {
                best = parsed
            }
        }

        return UnreadTitlesSummary(hasLoadedTitle: hasLoadedTitle, unread: best)
    }

    /// Records the latest unread count and returns an alert event only when the count increases
    /// after the startup settle window while alerts are enabled.
    public mutating func observe(
        unread: XUnreadCount?,
        now: Date,
        alertsEnabled: Bool
    ) -> NotificationAlertEvent? {
        let count = unread?.value ?? 0
        if startedAt == nil {
            startedAt = now
        }
        let inStartupGrace = now.timeIntervalSince(startedAt!) < startupGrace

        guard let previous = lastKnownCount else {
            lastKnownCount = count
            return nil
        }

        lastKnownCount = count
        guard !inStartupGrace, alertsEnabled, count > previous else {
            return nil
        }

        return NotificationAlertEvent(
            addedCount: count - previous,
            totalCount: count,
            isLowerBound: unread?.isLowerBound ?? false
        )
    }

    /// Clears tracked baseline state (for example after Clear Local Session).
    public mutating func reset() {
        startedAt = nil
        lastKnownCount = nil
    }
}
