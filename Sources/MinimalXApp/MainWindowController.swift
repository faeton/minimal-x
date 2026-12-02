import AppKit
import MinimalXCore
import OSLog
import WebKit

/// Main native macOS window controller hosting the transparent titlebar, quiet icon-only toolbar,
/// progress hairline, native pull-to-refresh ring, banner bar, and persistent `MinimalXWebEngine`.
@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    private static let logger = Logger(subsystem: "local.minimalx.app", category: "App")
    private static let toolbarIdentifier = NSToolbar.Identifier("MinimalXMainToolbarV3")
    private static let lockedWidth: CGFloat = 500
    private static let minHeight: CGFloat = 540

    private enum ToolbarItemID {
        static let home = NSToolbarItem.Identifier("minimalx.home")
        static let modeToggle = NSToolbarItem.Identifier("minimalx.modeToggle")
        static let composerToggle = NSToolbarItem.Identifier("minimalx.composerToggle")
        static let notifications = NSToolbarItem.Identifier("minimalx.notifications")
        static let newWindow = NSToolbarItem.Identifier("minimalx.newWindow")
        static let actionsMenu = NSToolbarItem.Identifier("minimalx.actionsMenu")
    }

    private let preferences: MinimalXPreferences
    private let launchForcedFullX: Bool
    private let isSecondaryWindow: Bool
    private let initialURLToLoad: URL?
    private let bannerView = MinimalXBannerView()
    private let webContainer = NSView()
    private let progressHairlineView = ProgressHairlineView()
    private let pullIndicatorView = PullToRefreshIndicatorView()
    private let errorPlaceholder = NSTextField(wrappingLabelWithString: "")

    private var engine: MinimalXWebEngine?
    private var appearanceObservation: NSKeyValueObservation?
    private var modeToggleButton: NSButton?
    private var composerToggleButton: NSButton?
    private var hideComposerMenuItem: NSMenuItem?
    private var inspectorMenuItem: NSMenuItem?
    private var appearanceMenuItems: [MinimalXAppearance: NSMenuItem] = [:]
    private var lastLoggedNavigationSignature: String = ""
    private var idleSchedule = IdleRefreshSchedule(now: Date())
    private var idleTimer: Timer?
    private var activityMonitor: Any?
    private var onWindowClosed: ((MainWindowController) -> Void)?

    var onMenuStateNeedsUpdate: (() -> Void)?
    var onOpenChildEngine: ((MinimalXWebEngine, WKWindowFeatures, MainWindowController) -> Void)?
    var onOpenURLInNewWindow: ((URL, MainWindowController) -> Void)?

    var isLaunchForcedFullX: Bool { launchForcedFullX }

    var isMinimalModeEnabled: Bool {
        engine?.isMinimalModeEnabled ?? (!launchForcedFullX && preferences.minimalModeEnabled)
    }

    var isHideInlineComposerEnabled: Bool {
        engine?.hideInlineComposer ?? preferences.hideInlineComposer
    }

    var isWebInspectorEnabled: Bool {
        engine?.webView.isInspectable ?? preferences.webInspectorEnabled
    }

    var currentAppearance: MinimalXAppearance {
        preferences.appearance
    }

    var isResolvedDark: Bool {
        preferences.appearance.resolveIsDark(systemIsDark: MinimalXAppearance.systemPrefersDark())
    }

    var canGoBack: Bool { engine?.canGoBack ?? false }
    var canGoForward: Bool { engine?.canGoForward ?? false }

    init(
        preferences: MinimalXPreferences,
        launchForcedFullX: Bool,
        existingEngine: MinimalXWebEngine? = nil,
        initialURL: URL? = nil,
        cascadeFrom parentWindow: NSWindow? = nil,
        restoredFrame: NSRect? = nil,
        isSecondary: Bool? = nil,
        onClose: ((MainWindowController) -> Void)? = nil
    ) {
        self.preferences = preferences
        self.launchForcedFullX = launchForcedFullX
        self.isSecondaryWindow = isSecondary ?? (existingEngine != nil || initialURL != nil || parentWindow != nil)
        self.initialURLToLoad = initialURL
        self.onWindowClosed = onClose

        let initialHeight = max(Self.minHeight, parentWindow?.contentRect(forFrameRect: parentWindow?.frame ?? .zero).height ?? 900)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.lockedWidth, height: initialHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Minimal X"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unifiedCompact
        window.minSize = NSSize(width: Self.lockedWidth, height: Self.minHeight)
        window.maxSize = NSSize(width: Self.lockedWidth, height: CGFloat.greatestFiniteMagnitude)
        window.contentMinSize = NSSize(width: Self.lockedWidth, height: Self.minHeight)
        window.contentMaxSize = NSSize(width: Self.lockedWidth, height: CGFloat.greatestFiniteMagnitude)
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self

        setupToolbar(for: window)
        setupContentLayout(in: window)
        if isSecondaryWindow {
            if let parentWindow {
                let parentFrame = parentWindow.frame
                let targetHeight = max(Self.minHeight, parentFrame.size.height)
                var origin = NSPoint(x: parentFrame.origin.x + 28, y: parentFrame.origin.y - 28)
                if let visible = parentWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                    if origin.x + Self.lockedWidth > visible.maxX {
                        origin.x = max(visible.minX, parentFrame.origin.x - 28)
                    }
                    if origin.y < visible.minY {
                        origin.y = visible.minY
                    }
                }
                window.setFrame(
                    NSRect(x: origin.x, y: origin.y, width: Self.lockedWidth, height: targetHeight),
                    display: false
                )
            }
        } else {
            window.setFrameAutosaveName("MinimalXMainWindow")
            // Enforce locked minimal width even if an earlier version saved a different frame.
            let savedFrame = window.frame
            if savedFrame.size.width != Self.lockedWidth {
                let clamped = NSRect(
                    x: savedFrame.origin.x,
                    y: savedFrame.origin.y,
                    width: Self.lockedWidth,
                    height: max(Self.minHeight, savedFrame.size.height)
                )
                window.setFrame(clamped, display: false)
            }
        }
        if let restoredFrame = Self.validatedRestoredFrame(restoredFrame) {
            window.setFrame(restoredFrame, display: false)
        }
        setupAppearanceObserver(for: window)
        wireBannerActions()
        startIdleRefreshTracking()
        if let existingEngine {
            attachEngine(existingEngine)
        } else {
            startEngine()
        }
    }

    /// Accepts a saved frame only when it still overlaps a connected screen; width stays locked.
    private static func validatedRestoredFrame(_ frame: NSRect?) -> NSRect? {
        guard let frame, frame.width > 0, frame.height > 0 else { return nil }
        let locked = NSRect(
            x: frame.origin.x,
            y: frame.origin.y,
            width: lockedWidth,
            height: max(minHeight, frame.height)
        )
        // Require a usable visible area (not a sliver) so a window saved on a detached display is not lost.
        let onScreen = NSScreen.screens.contains { screen in
            let visible = screen.visibleFrame.intersection(locked)
            return visible.width >= 200 && visible.height >= 200
        }
        return onScreen ? locked : nil
    }

    /// Snapshot of this window for relaunch, or nil when it is not open on screen.
    func windowSnapshot() -> MinimalXWindowSnapshot? {
        guard let window, window.isVisible || window.isMiniaturized else { return nil }
        let url = engine?.currentURL ?? initialURLToLoad ?? XURLPolicy.homeURL
        return MinimalXWindowSnapshot(
            url: url.absoluteString,
            frame: NSStringFromRect(window.frame)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - NSWindowDelegate

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: Self.lockedWidth, height: max(Self.minHeight, frameSize.height))
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        NSRect(
            x: window.frame.origin.x,
            y: newFrame.origin.y,
            width: Self.lockedWidth,
            height: max(Self.minHeight, newFrame.size.height)
        )
    }

    func windowWillClose(_ notification: Notification) {
        if isSecondaryWindow {
            stopIdleRefreshTracking()
            engine?.tearDown()
            engine = nil
            let callback = onWindowClosed
            onWindowClosed = nil
            callback?(self)
            return
        }
        Task { [weak self] in
            await self?.engine?.pauseAllMedia()
        }
    }

    // MARK: - Public Commands (Toolbar + Menu Bar)

    @objc func navigateHome(_ sender: Any?) {
        engine?.smartHome()
    }

    @objc func openNotifications(_ sender: Any?) {
        Task { [weak self] in
            await self?.engine?.openNotifications()
        }
    }

    /// Opens an identical window showing the current page, offset near this one.
    @objc func openDuplicateWindow(_ sender: Any?) {
        onOpenURLInNewWindow?(XURLPolicy.duplicableURL(engine?.currentURL), self)
    }

    @objc func navigateBack(_ sender: Any?) {
        engine?.goBack()
    }

    @objc func navigateForward(_ sender: Any?) {
        engine?.goForward()
    }

    @objc func reloadPage(_ sender: Any?) {
        engine?.refreshFeed()
    }

    @objc func toggleMinimalMode(_ sender: Any?) {
        let next = !isMinimalModeEnabled
        preferences.minimalModeEnabled = next
        engine?.setMinimalModeEnabled(next)
        syncControls()
    }

    @objc func toggleHideInlineComposer(_ sender: Any?) {
        let next = !isHideInlineComposerEnabled
        preferences.hideInlineComposer = next
        engine?.setHideInlineComposer(next)
        syncControls()
    }

    @objc func toggleWebInspector(_ sender: Any?) {
        let next = !isWebInspectorEnabled
        preferences.webInspectorEnabled = next
        engine?.webView.isInspectable = next
        syncControls()
    }

    @objc func selectDarkAppearance(_ sender: Any?) {
        setAppearance(.dark)
    }

    @objc func selectLightAppearance(_ sender: Any?) {
        setAppearance(.light)
    }

    @objc func selectSystemAppearance(_ sender: Any?) {
        setAppearance(.system)
    }

    @objc func openCurrentPageInSafari(_ sender: Any?) {
        let target = engine?.currentURL ?? XURLPolicy.homeURL
        NSWorkspace.shared.open(target)
    }

    @objc func zoomIn(_ sender: Any?) {
        guard let webView = engine?.webView else { return }
        webView.pageZoom = min(2.0, webView.pageZoom + 0.1)
    }

    @objc func zoomOut(_ sender: Any?) {
        guard let webView = engine?.webView else { return }
        webView.pageZoom = max(0.7, webView.pageZoom - 0.1)
    }

    @objc func resetZoom(_ sender: Any?) {
        engine?.webView.pageZoom = 1.0
    }

    @objc func requestClearLocalSession(_ sender: Any?) {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clear Local Session?"
        alert.informativeText = "This removes locally stored X cookies, cache, and website data on this Mac, then reloads the X sign-in page. It does not revoke sessions on other devices."
        alert.addButton(withTitle: "Clear Local Session")
        alert.addButton(withTitle: "Cancel")

        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.engine?.clearLocalSession(
                    reloadAfterClear: true,
                    reseedDarkCookie: self.isResolvedDark
                )
            }
        }
    }

    func setAppearance(_ next: MinimalXAppearance) {
        preferences.appearance = next
        NSApp.appearance = next.nsAppearance()
        syncAppearance()
        syncControls()
        let resolvedDark = isResolvedDark
        Task { [weak self] in
            await self?.engine?.updateAppearanceCookieAndReload(resolvedDark: resolvedDark)
        }
    }

    // MARK: - Idle Auto-Refresh

    /// Any key press, click, scroll, or trackpad gesture in this window restarts the 5-minute countdown.
    private func startIdleRefreshTracking() {
        idleSchedule = IdleRefreshSchedule(interval: preferences.idleRefreshInterval, now: Date())
        let activityEvents: NSEvent.EventTypeMask = [
            .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged,
            .scrollWheel, .magnify, .swipe, .rotate, .smartMagnify,
        ]
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: activityEvents) { [weak self] event in
            if let self, event.window === self.window {
                self.idleSchedule.noteActivity(at: Date())
            }
            return event
        }
        scheduleIdleTimer()
    }

    private func stopIdleRefreshTracking() {
        idleTimer?.invalidate()
        idleTimer = nil
        if let activityMonitor {
            NSEvent.removeMonitor(activityMonitor)
        }
        activityMonitor = nil
    }

    private func scheduleIdleTimer() {
        idleTimer?.invalidate()
        // Activity only moves the deadline; the timer re-checks it when it fires instead of being rebuilt per event.
        let delay = max(1, idleSchedule.delayUntilDue(now: Date()))
        idleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleIdleTimerFired()
            }
        }
        idleTimer?.tolerance = 2
    }

    private func handleIdleTimerFired() {
        guard idleSchedule.isDue(now: Date()) else {
            scheduleIdleTimer()
            return
        }
        guard let engine, window?.isVisible == true || window?.isMiniaturized == true else {
            idleSchedule.didAttemptRefresh(at: Date(), refreshed: false)
            scheduleIdleTimer()
            return
        }
        Task { @MainActor [weak self] in
            let blocker = await engine.refreshIfIdleSafe()
            guard let self else { return }
            Self.logger.notice("Idle auto-refresh \(blocker == nil ? "performed" : "deferred reason=\(blocker ?? "")", privacy: .public)")
            self.idleSchedule.didAttemptRefresh(at: Date(), refreshed: blocker == nil)
            self.scheduleIdleTimer()
        }
    }

    // MARK: - Engine Bootstrap

    private func startEngine() {
        let initialMinimal = !launchForcedFullX && preferences.minimalModeEnabled
        let initialHideComposer = preferences.hideInlineComposer
        let initialInspectable = preferences.webInspectorEnabled

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let options = MinimalXEngineOptions(
                    initialMinimalModeEnabled: initialMinimal,
                    initialHideInlineComposer: initialHideComposer,
                    healthCheckDelaySeconds: 8.0,
                    isInspectable: initialInspectable,
                    presentPopupWindows: true,
                    autoRestoreMinimalAfterLogin: !self.launchForcedFullX
                )
                let created = try await MinimalXWebEngine.make(
                    frame: self.webContainer.bounds,
                    websiteDataStore: .default(),
                    options: options
                )
                self.attachEngine(created)
                Self.logger.notice(
                    "MinimalX engine started (minimal=\(initialMinimal), forcedFullX=\(self.launchForcedFullX), secondary=\(self.isSecondaryWindow), appearance=\(self.preferences.appearance.rawValue, privacy: .public), bundle=\(Bundle.main.bundleIdentifier ?? "none", privacy: .public), windowFrame=\(NSStringFromRect(self.window?.frame ?? .zero), privacy: .public))"
                )
                if let initialURL = self.initialURLToLoad, self.isSecondaryWindow {
                    created.loadURL(initialURL)
                } else if let initialURL = self.initialURLToLoad, initialURL != XURLPolicy.homeURL {
                    // Main window restored from the previous run at a non-home page.
                    await created.loadURLEnsuringThemeCookie(initialURL, resolvedDark: self.isResolvedDark)
                } else if !self.preferences.didSeedV1DarkCookie && self.isResolvedDark {
                    // One-time V0 -> V1 migration so an existing V0 light-mode session starts dark on first V1 launch.
                    self.preferences.didSeedV1DarkCookie = true
                    await created.updateAppearanceCookieOnly(resolvedDark: true)
                    created.loadHome()
                } else {
                    await created.loadHomeEnsuringThemeCookie(resolvedDark: self.isResolvedDark)
                }
            } catch {
                Self.logger.error("Failed to start MinimalX engine: \(error.localizedDescription, privacy: .public)")
                self.errorPlaceholder.stringValue = "Minimal X could not start: \(error.localizedDescription)"
                self.errorPlaceholder.isHidden = false
                self.bannerView.apply(state: .resourceWarning(error.localizedDescription))
            }
        }
    }

    private func attachEngine(_ created: MinimalXWebEngine) {
        engine = created
        errorPlaceholder.isHidden = true

        let webView = created.webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.alphaValue = created.isContentCovered ? 0 : 1
        webContainer.addSubview(webView, positioned: .below, relativeTo: pullIndicatorView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),
            webView.topAnchor.constraint(equalTo: webContainer.topAnchor),
            webView.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor),
        ])

        syncAppearance()

        created.onRevealChange = { [weak self] covered, reason in
            self?.handleRevealChange(covered: covered, reason: reason)
        }
        created.onPostLoginStateRestored = { [weak self] minimal, hideComposer in
            guard let self else { return }
            self.preferences.minimalModeEnabled = minimal
            self.preferences.hideInlineComposer = hideComposer
            self.syncControls()
        }
        created.onCreateChildWindow = { [weak self] childEngine, features in
            guard let self else { return }
            self.onOpenChildEngine?(childEngine, features, self)
        }
        created.onOpenURLInNewWindow = { [weak self] url in
            guard let self else { return }
            self.onOpenURLInNewWindow?(url, self)
        }
        created.onCloseRequested = { [weak self] in
            guard let self, self.isSecondaryWindow else { return }
            self.window?.close()
        }
        created.onBannerChange = { [weak self] state in
            self?.bannerView.apply(state: state)
        }
        created.onThemeColorChange = { [weak self] _ in
            self?.syncAppearance()
        }
        created.onPullVisualStateChange = { [weak self] visual, isRefreshing in
            self?.pullIndicatorView.update(state: visual, isRefreshing: isRefreshing)
        }
        created.onStateChange = { [weak self] in
            guard let self else { return }
            self.syncControls()
            if let engine = self.engine {
                let hairlineActive = engine.isLoading || engine.isContentCovered
                let hairlineProgress = (engine.isContentCovered && !engine.isLoading)
                    ? max(0.9, engine.estimatedProgress)
                    : engine.estimatedProgress
                self.progressHairlineView.update(
                    progress: hairlineProgress,
                    isLoading: hairlineActive
                )
                self.logNavigationStateIfNeeded(for: engine)
            }
        }

        if launchForcedFullX {
            bannerView.apply(state: .resourceWarning("Option key held at launch — started in Full X mode."))
        } else {
            bannerView.apply(state: created.bannerState)
        }
        syncControls()
    }

    private func handleRevealChange(covered: Bool, reason: String) {
        guard let engine, let webView = self.engine?.webView else { return }

        if covered {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                webView.animator().alphaValue = 0
            }
            webView.alphaValue = 0
            return
        }

        logNavigationStateIfNeeded(for: engine, forceWhenCoveredTransitions: true)
        let pageState = engine.lastPageState
        Self.logger.notice(
            "Reveal reason=\(reason, privacy: .public) minimalActive=\(pageState?.minimalActive ?? false) composerHidden=\(pageState?.composerHidden ?? false) postBtn=\(pageState?.composerIncludesPostButton ?? false) tweets=\(pageState?.tweetCount ?? 0)"
        )

        let duration: TimeInterval = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.15
        if duration == 0 {
            webView.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                webView.animator().alphaValue = 1
            }
        }
    }

    private func logNavigationStateIfNeeded(
        for engine: MinimalXWebEngine,
        forceWhenCoveredTransitions: Bool = false
    ) {
        guard let pageState = engine.lastPageState,
              (!engine.isLoading || forceWhenCoveredTransitions) else {
            return
        }
        let host = engine.currentURL?.host ?? "none"
        let title = engine.webView.title ?? ""
        let signature = "\(host)|\(pageState.pathname)|\(title)|\(pageState.minimalActive)|\(pageState.reason.rawValue)|\(pageState.composerHidden)|\(pageState.composerIncludesPostButton)|\(pageState.composerStopReason)"
        guard signature != lastLoggedNavigationSignature else { return }
        lastLoggedNavigationSignature = signature
        let winFrame = NSStringFromRect(window?.frame ?? .zero)
        let minW = Int((window?.minSize.width ?? 0).rounded())
        let maxW = Int((window?.maxSize.width ?? 0).rounded())
        let contentW = Int((window?.contentView?.bounds.width ?? 0).rounded())
        Self.logger.notice(
            "Loaded host=\(host, privacy: .public) path=\(pageState.pathname, privacy: .private) title=\(title, privacy: .private) minimalActive=\(pageState.minimalActive) reason=\(pageState.reason.rawValue, privacy: .public) composerHidden=\(pageState.composerHidden) postBtn=\(pageState.composerIncludesPostButton) stop=\(pageState.composerStopReason, privacy: .public) depth=\(pageState.composerDepth) windowFrame=\(winFrame, privacy: .public) contentW=\(contentW, privacy: .public) minW=\(minW, privacy: .public) maxW=\(maxW, privacy: .public)"
        )
    }

    // MARK: - Layout & Appearance

    private func setupContentLayout(in window: NSWindow) {
        // Keep translatesAutoresizingMaskIntoConstraints = true on NSWindow.contentView so Auto Layout
        // never overrides NSWindow's locked 500pt width with an intrinsic hugging size.
        let rootView = NSView(frame: window.contentRect(forFrameRect: window.frame))
        rootView.autoresizingMask = [.width, .height]

        webContainer.translatesAutoresizingMaskIntoConstraints = false
        errorPlaceholder.alignment = .center
        errorPlaceholder.textColor = .secondaryLabelColor
        errorPlaceholder.font = NSFont.systemFont(ofSize: 13)
        errorPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        errorPlaceholder.isHidden = true

        webContainer.addSubview(errorPlaceholder)
        webContainer.addSubview(pullIndicatorView)
        webContainer.addSubview(progressHairlineView)

        rootView.addSubview(bannerView)
        rootView.addSubview(webContainer)
        window.contentView = rootView

        NSLayoutConstraint.activate([
            bannerView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            bannerView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            bannerView.topAnchor.constraint(equalTo: rootView.topAnchor),

            webContainer.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            webContainer.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            webContainer.topAnchor.constraint(equalTo: bannerView.bottomAnchor),
            webContainer.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            progressHairlineView.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
            progressHairlineView.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),
            progressHairlineView.topAnchor.constraint(equalTo: webContainer.topAnchor),
            progressHairlineView.heightAnchor.constraint(equalToConstant: 2),

            pullIndicatorView.centerXAnchor.constraint(equalTo: webContainer.centerXAnchor),
            pullIndicatorView.topAnchor.constraint(equalTo: webContainer.topAnchor, constant: 10),
            pullIndicatorView.widthAnchor.constraint(equalToConstant: 28),
            pullIndicatorView.heightAnchor.constraint(equalToConstant: 28),

            errorPlaceholder.centerXAnchor.constraint(equalTo: webContainer.centerXAnchor),
            errorPlaceholder.centerYAnchor.constraint(equalTo: webContainer.centerYAnchor),
            errorPlaceholder.leadingAnchor.constraint(greaterThanOrEqualTo: webContainer.leadingAnchor, constant: 24),
            errorPlaceholder.trailingAnchor.constraint(lessThanOrEqualTo: webContainer.trailingAnchor, constant: -24),
        ])
    }

    private func setupAppearanceObserver(for window: NSWindow) {
        syncAppearance()
        appearanceObservation = window.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncAppearance()
                if self.preferences.appearance == .system {
                    await self.engine?.updateAppearanceCookieOnly(resolvedDark: self.isResolvedDark)
                }
            }
        }
    }

    private func syncAppearance() {
        guard let window else { return }
        syncModeToggleButton()
        syncComposerToggleButton()
        let isDark = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let canvasColor = engine?.pageThemeColor ?? (isDark ? .black : .white)
        window.backgroundColor = canvasColor
        engine?.applyAppearance(isDark: isDark, themeColor: canvasColor)
    }

    private func wireBannerActions() {
        bannerView.onSwitchToFullX = { [weak self] in
            guard let self else { return }
            self.preferences.minimalModeEnabled = false
            self.engine?.setMinimalModeEnabled(false)
            self.syncControls()
        }
        bannerView.onReload = { [weak self] in
            self?.engine?.refreshFeed()
        }
        bannerView.onOpenInSafari = { [weak self] in
            self?.openCurrentPageInSafari(nil)
        }
        bannerView.onDismiss = { [weak self] in
            self?.engine?.dismissBanner()
            self?.bannerView.apply(state: .none)
        }
    }

    private func syncControls() {
        syncModeToggleButton()
        syncComposerToggleButton()
        hideComposerMenuItem?.state = isHideInlineComposerEnabled ? .on : .off
        inspectorMenuItem?.state = isWebInspectorEnabled ? .on : .off
        for (option, item) in appearanceMenuItems {
            item.state = (option == currentAppearance) ? .on : .off
        }
        onMenuStateNeedsUpdate?()
    }

    private func syncModeToggleButton() {
        guard let button = modeToggleButton else { return }
        let minimal = isMinimalModeEnabled
        let desc = minimal ? "Left Panel Hidden (Minimal Mode)" : "Left Panel Visible (Full X)"
        button.image = toggleImage(Self.leftPanelSymbol, isShown: !minimal, description: desc)
        button.toolTip = minimal
            ? "Show Left Panel (⌘⇧M)"
            : "Hide Left Panel (⌘⇧M)"
    }

    private func syncComposerToggleButton() {
        guard let button = composerToggleButton else { return }
        let hidden = isHideInlineComposerEnabled
        let desc = hidden ? "Composer Hidden" : "Composer Visible"
        button.image = toggleImage(Self.composerSymbol, isShown: !hidden, description: desc)
        button.toolTip = hidden ? "Show Composer" : "Hide Composer"
    }

    // MARK: - Toolbar (Quiet Icon-Only Chrome)

    // Each icon names what appears on screen, so a glance at the toolbar tells the story:
    // sidebar.left = X's left panel; house = home feed; square.and.pencil = the post composer;
    // bell = notifications; plus.circle = one more window; ellipsis.circle = more actions.
    // Toggles keep one shape and only change brightness: white = shown, grey = hidden.
    private static let leftPanelSymbol = "sidebar.left"
    private static let composerSymbol = "square.and.pencil"

    /// Bakes the state color into the symbol: toolbar buttons draw template images in one system tint,
    /// which would hide the white/grey state.
    private func toggleImage(_ symbol: String, isShown: Bool, description: String) -> NSImage? {
        // Resolve concrete colors for the window's appearance: dynamic colors inside a baked image
        // can resolve against the wrong appearance and vanish.
        let appearance = window?.effectiveAppearance ?? NSApp.effectiveAppearance
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color: NSColor = isShown
            ? (isDark ? .white : .black)
            : NSColor(white: isDark ? 0.42 : 0.62, alpha: 1)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
        image?.isTemplate = false
        return image
    }

    private func setupToolbar(for window: NSWindow) {
        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            ToolbarItemID.modeToggle,
            ToolbarItemID.home,
            .flexibleSpace,
            ToolbarItemID.composerToggle,
            ToolbarItemID.notifications,
            ToolbarItemID.newWindow,
            ToolbarItemID.actionsMenu,
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case ToolbarItemID.home:
            let button = makeIconButton(symbol: "house", tooltip: "Home / Scroll to Top / Refresh (⌘⇧H)", action: #selector(navigateHome(_:)))
            let item = wrapButtonItem(id: itemIdentifier, label: "Home", button: button)
            item.isNavigational = true
            return item

        case ToolbarItemID.modeToggle:
            let button = makeIconButton(
                symbol: Self.leftPanelSymbol,
                tooltip: "Show Left Panel (⌘⇧M)",
                action: #selector(toggleMinimalMode(_:))
            )
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 30),
                button.heightAnchor.constraint(equalToConstant: 24),
            ])
            modeToggleButton = button
            syncModeToggleButton()
            let item = wrapButtonItem(id: itemIdentifier, label: "Left Panel", button: button)
            item.isNavigational = true
            return item

        case ToolbarItemID.composerToggle:
            let button = makeIconButton(
                symbol: Self.composerSymbol,
                tooltip: "Show Composer",
                action: #selector(toggleHideInlineComposer(_:))
            )
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 30),
                button.heightAnchor.constraint(equalToConstant: 24),
            ])
            composerToggleButton = button
            syncComposerToggleButton()
            return wrapButtonItem(id: itemIdentifier, label: "Composer", button: button)

        case ToolbarItemID.notifications:
            let button = makeFixedIconButton(
                symbol: "bell",
                tooltip: "Notifications (⌘⇧N)",
                action: #selector(openNotifications(_:))
            )
            return wrapButtonItem(id: itemIdentifier, label: "Notifications", button: button)

        case ToolbarItemID.newWindow:
            let button = makeFixedIconButton(
                symbol: "plus.circle",
                tooltip: "New Window (⌘N)",
                action: #selector(openDuplicateWindow(_:))
            )
            return wrapButtonItem(id: itemIdentifier, label: "New Window", button: button)

        case ToolbarItemID.actionsMenu:
            let menuItem = NSMenuToolbarItem(itemIdentifier: itemIdentifier)
            menuItem.label = "More"
            menuItem.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More")
            menuItem.showsIndicator = false
            menuItem.menu = makeActionsMenu()
            return menuItem

        default:
            return nil
        }
    }

    private func makeIconButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage(),
            target: self,
            action: action
        )
        button.bezelStyle = .texturedRounded
        button.toolTip = tooltip
        return button
    }

    private func makeFixedIconButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let button = makeIconButton(symbol: symbol, tooltip: tooltip, action: action)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 30),
            button.heightAnchor.constraint(equalToConstant: 24),
        ])
        return button
    }

    private func wrapButtonItem(id: NSToolbarItem.Identifier, label: String, button: NSButton) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.view = button
        return item
    }

    private func makeActionsMenu() -> NSMenu {
        let menu = NSMenu(title: "Actions")

        let composerItem = NSMenuItem(
            title: "Hide Composer",
            action: #selector(toggleHideInlineComposer(_:)),
            keyEquivalent: ""
        )
        composerItem.target = self
        composerItem.state = isHideInlineComposerEnabled ? .on : .off
        hideComposerMenuItem = composerItem
        menu.addItem(composerItem)

        let appearanceSubmenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceSubmenu = NSMenu(title: "Appearance")
        appearanceMenuItems.removeAll()

        let entries: [(MinimalXAppearance, String, Selector)] = [
            (.dark, "Dark", #selector(selectDarkAppearance(_:))),
            (.light, "Light", #selector(selectLightAppearance(_:))),
            (.system, "Use System Setting", #selector(selectSystemAppearance(_:))),
        ]
        for (option, title, action) in entries {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = (option == currentAppearance) ? .on : .off
            appearanceMenuItems[option] = item
            appearanceSubmenu.addItem(item)
        }
        appearanceSubmenuItem.submenu = appearanceSubmenu
        menu.addItem(appearanceSubmenuItem)

        let safariItem = NSMenuItem(
            title: "Open Current Page in Safari",
            action: #selector(openCurrentPageInSafari(_:)),
            keyEquivalent: ""
        )
        safariItem.target = self
        menu.addItem(safariItem)

        menu.addItem(.separator())

        let inspectorItem = NSMenuItem(
            title: "Enable Web Inspector",
            action: #selector(toggleWebInspector(_:)),
            keyEquivalent: ""
        )
        inspectorItem.target = self
        inspectorItem.state = isWebInspectorEnabled ? .on : .off
        inspectorMenuItem = inspectorItem
        menu.addItem(inspectorItem)

        menu.addItem(.separator())

        let clearItem = NSMenuItem(
            title: "Clear Local Session…",
            action: #selector(requestClearLocalSession(_:)),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        return menu
    }
}
