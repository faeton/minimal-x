import AppKit
import WebKit

/// Thin `WKWebView` subclass that observes trackpad `scrollWheel(with:)` events for native
/// pull-to-refresh without swallowing events or interfering with WebKit's threaded scrolling.
@MainActor
public final class MinimalXWebView: WKWebView {
    public var onScrollWheelSample: ((ScrollWheelSample) -> Void)?

    public override func scrollWheel(with event: NSEvent) {
        if let onScrollWheelSample {
            let sample = ScrollWheelSample(
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                phase: Self.mapPhase(event.phase),
                momentumPhase: Self.mapPhase(event.momentumPhase),
                deltaX: event.scrollingDeltaX,
                deltaY: event.scrollingDeltaY
            )
            onScrollWheelSample(sample)
        }
        super.scrollWheel(with: event)
    }

    private static func mapPhase(_ phase: NSEvent.Phase) -> ScrollGesturePhase {
        if phase.contains(.began) {
            return .began
        }
        if phase.contains(.changed) {
            return .changed
        }
        if phase.contains(.ended) {
            return .ended
        }
        if phase.contains(.cancelled) {
            return .cancelled
        }
        return .none
    }
}
