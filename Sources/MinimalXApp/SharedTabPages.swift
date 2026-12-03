import AppKit
import MinimalXCore
import OSLog

/// The app-wide Notifications and Search pages.
///
/// Every column keeps its own Home page, but Notifications and Search show the same thing everywhere,
/// so the app keeps one live page for each and lends it to whichever column shows that tab. The
/// column holding a page keeps its web view (on screen or hidden); when another column asks for it,
/// the holder lets go first and, if it was showing that tab, falls back to its own Home.
///
/// Memory: one page per column plus at most two shared pages. Notifications is preloaded once, a few
/// seconds after the first signed-in feed appears, and reloads quietly every five minutes while no
/// column shows it. Search starts the first time it is chosen.
@MainActor
final class SharedTabPages {
    static let shared = SharedTabPages()

    private static let logger = Logger(subsystem: "local.minimalx.app", category: "App")
    private static let preloadDelay: TimeInterval = 3

    private struct WeakColumn {
        weak var column: ColumnController?
    }

    private var engines: [XPageSection: MinimalXWebEngine] = [:]
    private var holders: [XPageSection: WeakColumn] = [:]
    private var waiters: [XPageSection: WeakColumn] = [:]
    private var creating: Set<XPageSection> = []
    private var loadedAt: [XPageSection: Date] = [:]
    private var refreshTimer: Timer?
    private var didSchedulePreload = false

    static func isShared(_ tab: XPageSection) -> Bool {
        tab != .home
    }

    func engine(for tab: XPageSection) -> MinimalXWebEngine? {
        engines[tab]
    }

    func isCreating(_ tab: XPageSection) -> Bool {
        creating.contains(tab)
    }

    func lastLoaded(_ tab: XPageSection) -> Date {
        loadedAt[tab] ?? .distantPast
    }

    func noteLoaded(_ tab: XPageSection) {
        loadedAt[tab] = Date()
    }

    /// Lends the page to `column`. The column that held it lets go first.
    func take(_ tab: XPageSection, for column: ColumnController) -> MinimalXWebEngine? {
        guard let engine = engines[tab] else { return nil }
        if let previous = holders[tab]?.column, previous !== column {
            previous.sharedPageWasTaken(tab)
        }
        holders[tab] = WeakColumn(column: column)
        if waiters[tab]?.column === column {
            waiters[tab] = nil
        }
        return engine
    }

    /// Marks that `column` is starting the page; other columns that choose the tab meanwhile wait for it.
    func beginCreating(_ tab: XPageSection) {
        creating.insert(tab)
    }

    func creationFailed(_ tab: XPageSection) {
        creating.remove(tab)
        waiters[tab] = nil
    }

    /// A column chose a tab whose page is still starting; it receives the page when it is ready.
    func wait(for tab: XPageSection, column: ColumnController) {
        waiters[tab] = WeakColumn(column: column)
    }

    /// Records a newly started page and its holder, then hands it to a column still waiting for it.
    func register(_ engine: MinimalXWebEngine, for tab: XPageSection, holder: ColumnController) {
        creating.remove(tab)
        engines[tab] = engine
        holders[tab] = WeakColumn(column: holder)
        loadedAt[tab] = Date()
        if tab == .notifications {
            startRefreshTimer()
        }
        Self.logger.notice("Shared \(tab.rawValue, privacy: .public) page started")
        if let waiter = waiters[tab]?.column, waiter !== holder, waiter.activeTab == tab {
            waiters[tab] = nil
            waiter.sharedPageBecameAvailable(tab)
        } else {
            waiters[tab] = nil
        }
    }

    /// A closing column hands back the pages it holds; they stay alive, out of any window, until a
    /// column chooses them again.
    func columnWillClose(_ column: ColumnController) {
        for (tab, holder) in holders where holder.column === column || holder.column == nil {
            engines[tab]?.webView.removeFromSuperview()
            holders[tab] = nil
        }
        for (tab, waiter) in waiters where waiter.column === column {
            waiters[tab] = nil
        }
    }

    /// Closes both shared pages (after clearing the local session). Columns showing them fall back to Home.
    func reset() {
        for (tab, engine) in engines {
            holders[tab]?.column?.sharedPageWasTaken(tab)
            engine.tearDown()
            engine.webView.removeFromSuperview()
        }
        engines.removeAll()
        holders.removeAll()
        waiters.removeAll()
        creating.removeAll()
        loadedAt.removeAll()
        refreshTimer?.invalidate()
        refreshTimer = nil
        didSchedulePreload = false
    }

    /// Preloads Notifications once, shortly after a column first shows a signed-in feed.
    func preloadNotificationsIfNeeded(from column: ColumnController) {
        guard !didSchedulePreload, engines[.notifications] == nil, !creating.contains(.notifications) else { return }
        didSchedulePreload = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.preloadDelay) { [weak self, weak column] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let column else {
                    // The column closed meanwhile: let the next feed that appears schedule it again.
                    self.didSchedulePreload = false
                    return
                }
                guard self.engines[.notifications] == nil, !self.creating.contains(.notifications) else { return }
                Self.logger.notice("Preloading the shared Notifications page")
                column.preloadSharedTab(.notifications)
            }
        }
    }

    private func startRefreshTimer() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNotificationsIfDue()
            }
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshNotificationsIfDue() {
        guard let engine = engines[.notifications] else { return }
        let holder = holders[.notifications]?.column
        let isVisible = holder?.activeTab == .notifications && (holder?.view.window?.isVisible ?? false)
        let due = NotificationsRefreshPolicy.shouldRefreshInBackground(
            lastLoadedAt: lastLoaded(.notifications),
            now: Date(),
            isVisible: isVisible,
            url: engine.currentURL,
            isLoading: engine.isLoading
        )
        guard due else { return }
        Self.logger.notice("Shared Notifications page refreshed in the background")
        reload(.notifications)
    }

    /// Reloads a shared page in place: its list again, or its root when it is not a usable page.
    func reload(_ tab: XPageSection) {
        guard let engine = engines[tab] else { return }
        loadedAt[tab] = Date()
        if XPageSection.needsRootReload(engine.currentURL) {
            engine.loadURL(tab.rootURL)
        } else {
            engine.refreshFeed()
        }
    }
}
