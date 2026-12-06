import AppKit
import WebKit

/// Thin `WKWebView` subclass that observes trackpad `scrollWheel(with:)` events for native
/// pull-to-refresh, and hands clearly sideways scrolling to the window's row of columns (the
/// enclosing `NSScrollView`) so a sideways swipe anywhere moves between columns. Everything else goes
/// to WebKit untouched, keeping its threaded scrolling intact.
@MainActor
public final class MinimalXWebView: WKWebView {
    public var onScrollWheelSample: ((ScrollWheelSample) -> Void)?
    public var onWillOpenContextMenu: ((NSMenu, NSEvent) -> Void)?
    private var sidewaysRouter = SidewaysScrollRouter()

    /// Whether the page's focus is in a text entry, as the bridge reports it; nil until it has said.
    public var pageTextFocus: Bool?

    /// With the page's focus outside any text entry there is nothing to paste into, so the web view
    /// lets `paste:` (⌘V, Edit > Paste) go on up the responder chain to the window, which opens a
    /// copied X link. Unknown counts as text, so pasting into a field never breaks.
    public override func responds(to aSelector: Selector!) -> Bool {
        if aSelector == #selector(NSText.paste(_:)), pageTextFocus == false {
            return false
        }
        return super.responds(to: aSelector)
    }

    public override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        onWillOpenContextMenu?(menu, event)
    }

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

        let columns = enclosingScrollView
        let canScrollColumns = columns.map(Self.canScrollSideways) ?? false
        switch sidewaysRouter.route(Self.routerEvent(for: event), canScrollColumns: canScrollColumns) {
        case .page:
            super.scrollWheel(with: event)
        case .columns:
            columns?.scrollWheel(with: event)
        case .columnsAndPage:
            columns?.scrollWheel(with: event)
            super.scrollWheel(with: event)
        }
    }

    private static func canScrollSideways(_ scrollView: NSScrollView) -> Bool {
        guard let document = scrollView.documentView else { return false }
        return document.frame.width > scrollView.contentView.bounds.width + 0.5
    }

    private static func routerEvent(for event: NSEvent) -> SidewaysScrollRouter.Event {
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        let phase = event.phase
        if phase.isEmpty {
            return event.momentumPhase.isEmpty ? .wheel(dx: dx, dy: dy) : .momentum(dx: dx, dy: dy)
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            return .gesture(.ended, dx: dx, dy: dy)
        }
        if phase.contains(.began) {
            return .gesture(.began, dx: dx, dy: dy)
        }
        if phase.contains(.mayBegin) {
            return .gesture(.mayBegin, dx: dx, dy: dy)
        }
        return .gesture(.changed, dx: dx, dy: dy)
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
