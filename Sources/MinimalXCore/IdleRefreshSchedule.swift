import Foundation

/// Countdown for refreshing a window after a period of total user inactivity.
///
/// Every user action restarts the full countdown. When the countdown expires but the page is
/// busy (dialog, typing, playing media), the refresh retries shortly without waiting a full interval.
public struct IdleRefreshSchedule: Sendable, Equatable {
    public static let defaultInterval: TimeInterval = 5 * 60
    public static let defaultBlockedRetry: TimeInterval = 30

    public let interval: TimeInterval
    public let blockedRetry: TimeInterval
    /// Time from which the current countdown runs.
    public private(set) var countdownStart: Date
    /// Countdown length from `countdownStart` (shorter after a blocked attempt).
    public private(set) var countdownLength: TimeInterval

    public init(
        interval: TimeInterval = IdleRefreshSchedule.defaultInterval,
        blockedRetry: TimeInterval = IdleRefreshSchedule.defaultBlockedRetry,
        now: Date
    ) {
        self.interval = interval
        self.blockedRetry = blockedRetry
        self.countdownStart = now
        self.countdownLength = interval
    }

    /// Restarts the full countdown after any user action.
    public mutating func noteActivity(at now: Date) {
        countdownStart = now
        countdownLength = interval
    }

    public func isDue(now: Date) -> Bool {
        delayUntilDue(now: now) <= 0
    }

    public func delayUntilDue(now: Date) -> TimeInterval {
        max(0, countdownStart.addingTimeInterval(countdownLength).timeIntervalSince(now))
    }

    /// Records an expired countdown: a performed refresh restarts the full interval; a blocked one retries soon.
    public mutating func didAttemptRefresh(at now: Date, refreshed: Bool) {
        countdownStart = now
        countdownLength = refreshed ? interval : blockedRetry
    }
}
