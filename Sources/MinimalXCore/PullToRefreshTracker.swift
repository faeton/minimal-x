import CoreGraphics
import Foundation

/// Normalized trackpad scroll gesture phase independent of `NSEvent` construction.
public enum ScrollGesturePhase: Sendable, Equatable {
    case none
    case began
    case changed
    case ended
    case cancelled
}

/// Platform-neutral snapshot of one trackpad/mouse scroll wheel event.
public struct ScrollWheelSample: Sendable, Equatable {
    public let hasPreciseDeltas: Bool
    public let phase: ScrollGesturePhase
    public let momentumPhase: ScrollGesturePhase
    public let deltaX: CGFloat
    public let deltaY: CGFloat

    public init(
        hasPreciseDeltas: Bool,
        phase: ScrollGesturePhase,
        momentumPhase: ScrollGesturePhase,
        deltaX: CGFloat,
        deltaY: CGFloat
    ) {
        self.hasPreciseDeltas = hasPreciseDeltas
        self.phase = phase
        self.momentumPhase = momentumPhase
        self.deltaX = deltaX
        self.deltaY = deltaY
    }
}

/// Live page eligibility inputs evaluated during a pull-to-refresh gesture.
public struct PullToRefreshContext: Sendable, Equatable {
    public let atTop: Bool
    public let isRefreshing: Bool
    public let isDialogOpen: Bool
    public let isAllowedRoute: Bool

    public init(
        atTop: Bool,
        isRefreshing: Bool,
        isDialogOpen: Bool,
        isAllowedRoute: Bool
    ) {
        self.atTop = atTop
        self.isRefreshing = isRefreshing
        self.isDialogOpen = isDialogOpen
        self.isAllowedRoute = isAllowedRoute
    }

    public var isEligible: Bool {
        atTop && !isRefreshing && !isDialogOpen && isAllowedRoute
    }
}

/// Visual pull progress presented by the native indicator overlay.
public struct PullToRefreshVisualState: Sendable, Equatable {
    public static let idle = PullToRefreshVisualState(isTracking: false, progress: 0, isArmed: false)

    public let isTracking: Bool
    public let progress: CGFloat
    public let isArmed: Bool

    public init(isTracking: Bool, progress: CGFloat, isArmed: Bool) {
        self.isTracking = isTracking
        self.progress = progress
        self.isArmed = isArmed
    }
}

/// Side-effect events emitted by `PullToRefreshTracker`.
public enum PullToRefreshEvent: Sendable, Equatable {
    case stateChanged(PullToRefreshVisualState)
    case didArm
    case didTriggerRefresh
}

/// Deterministic macOS trackpad pull-to-refresh state machine.
///
/// Rules:
/// - Ignores non-precise wheel mice (`hasPreciseDeltas == false`).
/// - Ignores momentum inertia (`momentumPhase != .none`) so fast flings to top never refresh.
/// - Requires the gesture to `.began` while already at the top on an eligible non-auth page.
/// - Cancels on horizontal swipes (`|dx| > 1.5 * |dy|`) to preserve Back/Forward gestures.
/// - Arms at 600 pt with a single `.didArm` haptic trigger and disarms below 480 pt (hysteresis).
/// - Fires `.didTriggerRefresh` once when `.ended` while armed.
public struct PullToRefreshTracker: Sendable {
    public static let armThreshold: CGFloat = 600
    public static let disarmThreshold: CGFloat = 480
    public static let horizontalCancelRatio: CGFloat = 1.5

    public private(set) var isTracking: Bool = false
    public private(set) var distance: CGFloat = 0
    public private(set) var isArmed: Bool = false

    public var visualState: PullToRefreshVisualState {
        PullToRefreshVisualState(
            isTracking: isTracking,
            progress: min(1, max(0, distance / Self.armThreshold)),
            isArmed: isArmed
        )
    }

    public init() {}

    @discardableResult
    public mutating func observe(
        _ sample: ScrollWheelSample,
        context: PullToRefreshContext
    ) -> [PullToRefreshEvent] {
        guard sample.hasPreciseDeltas else {
            return []
        }

        // Never track or trigger from momentum inertia.
        if sample.momentumPhase != .none {
            return []
        }

        switch sample.phase {
        case .began:
            let wasTracking = isTracking
            distance = 0
            isArmed = false
            isTracking = context.isEligible
            if isTracking || wasTracking {
                return [.stateChanged(visualState)]
            }
            return []

        case .changed:
            guard isTracking else {
                return []
            }
            guard context.isEligible else {
                return cancelTracking()
            }

            let absX = abs(sample.deltaX)
            let absY = abs(sample.deltaY)
            if absX > 2.0 && absX > Self.horizontalCancelRatio * absY {
                return cancelTracking()
            }

            distance = max(0, distance + sample.deltaY)
            if distance <= 0 && sample.deltaY < 0 {
                return cancelTracking()
            }

            var events: [PullToRefreshEvent] = []
            if !isArmed && distance >= Self.armThreshold {
                isArmed = true
                events.append(.didArm)
            } else if isArmed && distance < Self.disarmThreshold {
                isArmed = false
            }
            events.append(.stateChanged(visualState))
            return events

        case .ended:
            guard isTracking else {
                return []
            }
            let shouldRefresh = isArmed && context.isEligible
            isTracking = false
            distance = 0
            isArmed = false
            var events: [PullToRefreshEvent] = [.stateChanged(.idle)]
            if shouldRefresh {
                events.append(.didTriggerRefresh)
            }
            return events

        case .cancelled:
            guard isTracking else {
                return []
            }
            return cancelTracking()

        case .none:
            return []
        }
    }

    public mutating func reset() -> [PullToRefreshEvent] {
        guard isTracking || distance > 0 || isArmed else {
            return []
        }
        return cancelTracking()
    }

    private mutating func cancelTracking() -> [PullToRefreshEvent] {
        isTracking = false
        distance = 0
        isArmed = false
        return [.stateChanged(.idle)]
    }
}
