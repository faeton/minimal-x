import AppKit
import MinimalXCore
import OSLog

/// One hidden, already loaded Home page kept ready for the next new column.
///
/// Starting a page means X booting its whole web app (about two seconds), even though its files come
/// from the disk cache. A new column that shows an X page (a copy, a link, a replacement at the column
/// limit) takes this page over instead and, when it needs another page than Home, moves it there
/// through X's own router, which shows a post in a fraction of a second. A fresh spare starts a few
/// seconds later, so there is at most one extra page, out of any window, at any time.
@MainActor
final class WarmColumnPage {
    static let shared = WarmColumnPage()

    private static let logger = Logger(subsystem: "local.minimalx.app", category: "App")
    /// Wait after a feed appears (or a spare is taken) before starting a spare, so it never competes
    /// with the page the user is looking at.
    private static let startDelay: TimeInterval = 6
    /// A spare older than this reloads its feed while nobody is looking, so a new column is never stale.
    private static let maxAge: TimeInterval = 10 * 60

    private struct Spare {
        let engine: MinimalXWebEngine
        var loadedAt: Date
        let isDark: Bool
    }

    private var spare: Spare?
    private var isCreating = false
    private var isScheduled = false
    private var ageTimer: Timer?
    /// Bumped by `reset()` so a spare still starting is thrown away.
    private var generation = 0

    /// Starts a spare soon, using `column`'s settings, unless one exists or is on its way.
    func prepareSoon(from column: ColumnController) {
        guard spare == nil, !isCreating, !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startDelay) { [weak self, weak column] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                guard let column, self.spare == nil, !self.isCreating else { return }
                // On a slow connection the spare would take bandwidth from the page the user waits for.
                if Self.isAnyVisiblePageLoading {
                    self.prepareSoon(from: column)
                    return
                }
                self.start(from: column)
            }
        }
    }

    /// True while a page on screen in any window is still loading.
    static var isAnyVisiblePageLoading: Bool {
        NSApp.windows.contains { window in
            window.isVisible && (window.windowController as? MainWindowController)?.isAnyColumnLoading == true
        }
    }

    /// Hands the spare to a new column: a Home page in the current appearance that is not signed out.
    /// It may still be loading (when X is slow, a page already on its way beats a fresh one). Nil
    /// otherwise, and the column starts its own page.
    func take(isDark: Bool) -> MinimalXWebEngine? {
        guard let current = spare else { return nil }
        let engine = current.engine
        guard current.isDark == isDark,
              XURLPolicy.isHomeFeed(url: engine.currentURL),
              engine.lastPageState?.hasSignedOutMarker != true else {
            discard(reason: current.isDark != isDark ? "appearance changed" : "not a signed-in Home page")
            return nil
        }
        spare = nil
        Self.logger.notice("New column took the preloaded page")
        return engine
    }

    /// Closes the spare (after clearing the local session).
    func reset() {
        generation += 1
        discard(reason: "reset")
        isCreating = false
        isScheduled = false
    }

    private func start(from column: ColumnController) {
        isCreating = true
        let startedGeneration = generation
        let isDark = column.isDarkAppearance
        Task { @MainActor [weak self, weak column] in
            guard let self else { return }
            let engine = await column?.makePreloadedPage()
            self.isCreating = false
            guard let engine else { return }
            guard self.generation == startedGeneration, self.spare == nil else {
                engine.tearDown()
                return
            }
            self.spare = Spare(engine: engine, loadedAt: Date(), isDark: isDark)
            self.startAgeTimer()
            Self.logger.notice("Preloaded page started for the next column")
        }
    }

    private func discard(reason: String) {
        guard let current = spare else { return }
        spare = nil
        current.engine.tearDown()
        current.engine.webView.removeFromSuperview()
        Self.logger.notice("Preloaded page closed (\(reason, privacy: .public))")
    }

    private func startAgeTimer() {
        guard ageTimer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshIfOld()
            }
        }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        ageTimer = timer
    }

    private func refreshIfOld() {
        guard var current = spare, !current.engine.isLoading,
              Date().timeIntervalSince(current.loadedAt) >= Self.maxAge else { return }
        current.loadedAt = Date()
        spare = current
        current.engine.refreshFeed()
    }
}
