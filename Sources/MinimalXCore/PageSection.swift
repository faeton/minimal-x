import Foundation

/// The X pages a column's toolbar switcher can show as current, in switcher order.
public enum XPageSection: String, CaseIterable, Sendable {
    case home
    case grok
    case notifications
    case search

    /// The section an X page belongs to, or nil for every other page (posts, profiles, lists, sign-in, other sites).
    public static func of(_ url: URL?) -> XPageSection? {
        guard let url, XURLPolicy.isPrimaryXWebHost(url) else { return nil }
        var path = url.path.lowercased()
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        if path == "/home" {
            return .home
        }
        // `/i/grok-redirect` is not Grok: it forwards to another site.
        if path == "/i/grok" || path.hasPrefix("/i/grok/") {
            return .grok
        }
        if path == "/notifications" || path.hasPrefix("/notifications/") {
            return .notifications
        }
        if path == "/explore" || path.hasPrefix("/explore/") || path == "/search" {
            return .search
        }
        return nil
    }
}

/// A parsed unread notification count from X's page title, such as `(3)` or `(20+)`.
public struct XUnreadCount: Equatable, Sendable {
    public let value: Int
    public let isLowerBound: Bool

    public init(value: Int, isLowerBound: Bool = false) {
        self.value = value
        self.isLowerBound = isLowerBound
    }

    /// Badge text capped at `XPageTitle.maxBadgeCount` ("3", "20+", "99+").
    public var badgeText: String {
        if value > XPageTitle.maxBadgeCount {
            return "\(XPageTitle.maxBadgeCount)+"
        }
        return isLowerBound ? "\(value)+" : "\(value)"
    }
}

/// Reads X's unread count from its page title, which X writes as "(3) Home / X".
public enum XPageTitle {
    /// Most a badge shows before switching to "99+".
    public static let maxBadgeCount = 99

    /// Parsed unread count from a page title, or nil when the title carries no count or zero.
    public static func unreadCount(fromTitle title: String?) -> XUnreadCount? {
        guard let title, title.hasPrefix("(") else { return nil }
        let inside = title.dropFirst().prefix { $0 != ")" }
        guard inside.count < title.count - 1 else { return nil } // no closing parenthesis
        let hasPlus = inside.hasSuffix("+")
        let digits = hasPlus ? inside.dropLast() : inside
        guard !digits.isEmpty, digits.count <= 6, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
              let count = Int(digits), count > 0 else {
            return nil
        }
        return XUnreadCount(value: count, isLowerBound: hasPlus)
    }

    /// Text for the unread badge ("3", "20+", "99+"), or nil when the title carries no count or a count of zero.
    public static func unreadBadgeText(fromTitle title: String?) -> String? {
        unreadCount(fromTitle: title)?.badgeText
    }
}
