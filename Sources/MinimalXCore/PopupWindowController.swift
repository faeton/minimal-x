import AppKit
import WebKit

/// Hosts a fallback popup `WKWebView` created via `window.open` when no app-level child
/// `MainWindowController` factory is registered, using the same `500pt` locked width constraints
/// and preserving WebKit's passed configuration and `window.opener` relationship.
@MainActor
public final class MinimalXPopupWindowController: NSWindowController, NSWindowDelegate {
    private static let lockedWidth: CGFloat = 500
    private static let minHeight: CGFloat = 540

    public let webView: WKWebView
    private var onClose: ((MinimalXPopupWindowController) -> Void)?

    public init(
        configuration: WKWebViewConfiguration,
        windowFeatures: WKWindowFeatures,
        navigationDelegate: (any WKNavigationDelegate)?,
        uiDelegate: (any WKUIDelegate)?,
        onClose: @escaping (MinimalXPopupWindowController) -> Void
    ) {
        let height = Self.clampedDimension(windowFeatures.height?.doubleValue, defaultValue: 900, min: Self.minHeight, max: 1100)
        let rect = NSRect(x: 0, y: 0, width: Self.lockedWidth, height: height)

        let childWebView = WKWebView(frame: rect, configuration: configuration)
        childWebView.navigationDelegate = navigationDelegate
        childWebView.uiDelegate = uiDelegate
        childWebView.autoresizingMask = [.width, .height]

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Minimal X"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: Self.lockedWidth, height: Self.minHeight)
        window.maxSize = NSSize(width: Self.lockedWidth, height: CGFloat.greatestFiniteMagnitude)
        window.contentMinSize = NSSize(width: Self.lockedWidth, height: Self.minHeight)
        window.contentMaxSize = NSSize(width: Self.lockedWidth, height: CGFloat.greatestFiniteMagnitude)
        window.collectionBehavior.insert(.fullScreenNone)
        window.contentView = childWebView
        window.isReleasedWhenClosed = false
        window.center()

        self.webView = childWebView
        self.onClose = onClose
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: Self.lockedWidth, height: max(Self.minHeight, frameSize.height))
    }

    public func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        NSRect(
            x: window.frame.origin.x,
            y: newFrame.origin.y,
            width: Self.lockedWidth,
            height: max(Self.minHeight, newFrame.size.height)
        )
    }

    public func closeAndRelease() {
        let callback = onClose
        onClose = nil
        window?.delegate = nil
        window?.close()
        callback?(self)
    }

    public func windowWillClose(_ notification: Notification) {
        let callback = onClose
        onClose = nil
        callback?(self)
    }

    private static func clampedDimension(
        _ value: Double?,
        defaultValue: CGFloat,
        min minVal: CGFloat,
        max maxVal: CGFloat
    ) -> CGFloat {
        guard let value, value.isFinite, value > 0 else {
            return defaultValue
        }
        return Swift.min(Swift.max(CGFloat(value), minVal), maxVal)
    }
}
