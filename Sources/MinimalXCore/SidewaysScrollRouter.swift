import CoreGraphics

/// Decides where a scroll event over a page goes: to the page (its own vertical scrolling), or to the
/// window's row of columns (sideways scrolling between columns).
///
/// A trackpad gesture picks its direction once, from its first movement, and keeps it to the end,
/// including the momentum that follows: a clearly horizontal swipe moves the columns, anything else
/// stays with the page. A mouse wheel decides per event (Shift+scroll and tilt wheels are sideways).
/// When the columns all fit on screen there is nothing to scroll, so everything stays with the page.
public struct SidewaysScrollRouter: Sendable {
    public enum Destination: Sendable, Equatable {
        case page
        case columns
        /// The columns take the event, and the page also receives it to close a gesture it saw begin.
        case columnsAndPage
    }

    public enum Stage: Sendable, Equatable {
        /// Fingers touched the trackpad but have not moved yet.
        case mayBegin
        case began
        case changed
        /// Ended or cancelled.
        case ended
    }

    public enum Event: Sendable, Equatable {
        /// A trackpad gesture event while fingers are down.
        case gesture(Stage, dx: CGFloat, dy: CGFloat)
        /// Momentum after the fingers lifted.
        case momentum(dx: CGFloat, dy: CGFloat)
        /// A mouse wheel event (no gesture phases).
        case wheel(dx: CGFloat, dy: CGFloat)
    }

    /// Horizontal movement must beat vertical movement by this factor to count as sideways.
    public static let dominance: CGFloat = 1.5

    private enum Lock: Sendable {
        case undecided
        case page
        case columns
    }

    private var lock: Lock = .page
    /// The page received part of the current gesture, so it must also receive its end.
    private var pageSawGesture = false

    public init() {}

    public static func isSideways(dx: CGFloat, dy: CGFloat) -> Bool {
        abs(dx) > 0 && abs(dx) > dominance * abs(dy)
    }

    public mutating func route(_ event: Event, canScrollColumns: Bool) -> Destination {
        switch event {
        case .wheel(let dx, let dy):
            return canScrollColumns && Self.isSideways(dx: dx, dy: dy) ? .columns : .page

        case .momentum:
            return lock == .columns ? .columns : .page

        case .gesture(.mayBegin, _, _):
            lock = .undecided
            pageSawGesture = true
            return .page

        case .gesture(.began, let dx, let dy):
            if lock != .undecided {
                // No touch-down event came first: a fresh gesture.
                pageSawGesture = false
            }
            lock = .undecided
            return decide(dx: dx, dy: dy, canScrollColumns: canScrollColumns)

        case .gesture(.changed, let dx, let dy):
            if lock == .undecided {
                return decide(dx: dx, dy: dy, canScrollColumns: canScrollColumns)
            }
            return lock == .columns ? .columns : .page

        case .gesture(.ended, _, _):
            switch lock {
            case .columns:
                return pageSawGesture ? .columnsAndPage : .columns
            case .undecided:
                lock = .page
                return .page
            case .page:
                return .page
            }
        }
    }

    private mutating func decide(dx: CGFloat, dy: CGFloat, canScrollColumns: Bool) -> Destination {
        guard canScrollColumns else {
            lock = .page
            pageSawGesture = true
            return .page
        }
        if dx == 0 && dy == 0 {
            // No movement yet: the page sees it, and the next event decides.
            pageSawGesture = true
            return .page
        }
        if Self.isSideways(dx: dx, dy: dy) {
            lock = .columns
            return .columns
        }
        lock = .page
        pageSawGesture = true
        return .page
    }
}
