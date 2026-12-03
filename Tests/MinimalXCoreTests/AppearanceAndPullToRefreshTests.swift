import AppKit
import Foundation
import Testing
import WebKit
@testable import MinimalXCore

@Suite("Appearance, Theme Cookies, and Pull-to-Refresh Tracker")
struct AppearanceAndPullToRefreshTests {
    @Test("Defaults to dark appearance and resolves dark/light/system deterministically")
    func appearanceDefaultAndResolution() {
        #expect(MinimalXAppearance.defaultAppearance == .dark)
        #expect(MinimalXAppearance.dark.resolveIsDark(systemIsDark: false) == true)
        #expect(MinimalXAppearance.dark.resolveIsDark(systemIsDark: true) == true)
        #expect(MinimalXAppearance.light.resolveIsDark(systemIsDark: false) == false)
        #expect(MinimalXAppearance.light.resolveIsDark(systemIsDark: true) == false)
        #expect(MinimalXAppearance.system.resolveIsDark(systemIsDark: true) == true)
        #expect(MinimalXAppearance.system.resolveIsDark(systemIsDark: false) == false)
    }

    @Test("Seeds night_mode=2 only when missing and never overwrites an existing user cookie on launch")
    @MainActor
    func themeCookieSeedingPolicy() async throws {
        _ = NSApplication.shared
        let dataStore = WKWebsiteDataStore.nonPersistent()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        // Retain a WKWebView bound to the store so WebKit keeps the ephemeral network session alive.
        let webView = WKWebView(frame: .zero, configuration: config)
        let store = dataStore.httpCookieStore
        defer { _ = (dataStore, webView) }

        // 1. Fresh store -> seeds night_mode=2 for .x.com when resolved dark.
        let seededFirst = await XThemeCookieManager.seedNightModeCookieIfMissing(
            in: store,
            resolvedDark: true
        )
        #expect(seededFirst == true)

        let afterSeed = await store.allCookies()
        let firstCookie = try #require(afterSeed.first { $0.name == XThemeCookieManager.cookieName })
        #expect(firstCookie.value == "2")
        #expect(firstCookie.domain.lowercased().contains("x.com"))
        #expect(firstCookie.isSecure)

        // 2. Calling seed again when present does nothing.
        let seededAgain = await XThemeCookieManager.seedNightModeCookieIfMissing(
            in: store,
            resolvedDark: true
        )
        #expect(seededAgain == false)

        // 3. User switches to Light inside X (`night_mode=0`) -> launch seed must NOT overwrite it.
        let userLight = try #require(XThemeCookieManager.makeNightModeCookie(value: "0"))
        await store.setCookie(userLight)

        let overwritten = await XThemeCookieManager.seedNightModeCookieIfMissing(
            in: store,
            resolvedDark: true
        )
        #expect(overwritten == false)
        let preserved = await store.allCookies().first { $0.name == XThemeCookieManager.cookieName }
        #expect(preserved?.value == "0")

        // 4. Explicit menu Appearance switch DOES update the cookie.
        await XThemeCookieManager.writeNightModeCookie(in: store, resolvedDark: true)
        let afterExplicitDark = await store.allCookies().first { $0.name == XThemeCookieManager.cookieName }
        #expect(afterExplicitDark?.value == "2")
    }

    @Test("Page loads align X's night_mode with the app's Appearance: Dark overrides Light, Dim counts as dark")
    @MainActor
    func themeCookieAlignsWithAppearance() async throws {
        // Pure decision table.
        #expect(XThemeCookieManager.alignedNightModeValue(existing: [], resolvedDark: true) == "2")
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["0"], resolvedDark: true) == "2")
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["2"], resolvedDark: true) == nil)
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["1"], resolvedDark: true) == nil)
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["2", "0"], resolvedDark: true) == "2")
        #expect(XThemeCookieManager.alignedNightModeValue(existing: [], resolvedDark: false) == nil)
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["0"], resolvedDark: false) == nil)
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["2"], resolvedDark: false) == "0")
        #expect(XThemeCookieManager.alignedNightModeValue(existing: ["1"], resolvedDark: false) == "0")

        _ = NSApplication.shared
        let dataStore = WKWebsiteDataStore.nonPersistent()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        let webView = WKWebView(frame: .zero, configuration: config)
        let store = dataStore.httpCookieStore
        defer { _ = (dataStore, webView) }
        func values() async -> [String] {
            await store.allCookies().filter { $0.name == XThemeCookieManager.cookieName }.map(\.value)
        }

        // The reported case: X saved Light (night_mode=0) while the app is Dark.
        await store.setCookie(try #require(XThemeCookieManager.makeNightModeCookie(value: "0")))
        #expect(await XThemeCookieManager.alignNightModeCookie(in: store, resolvedDark: true) == true)
        #expect(await values() == ["2"])
        // Already aligned: no write.
        #expect(await XThemeCookieManager.alignNightModeCookie(in: store, resolvedDark: true) == false)
        // App switched to Light.
        #expect(await XThemeCookieManager.alignNightModeCookie(in: store, resolvedDark: false) == true)
        #expect(await values() == ["0"])
    }

    @Test("PullToRefreshTracker ignores wheel mice, momentum inertia, mid-scroll pulls, and horizontal swipes")
    func pullTrackerRejections() {
        var tracker = PullToRefreshTracker()
        let eligible = PullToRefreshContext(atTop: true, isRefreshing: false, isDialogOpen: false, isAllowedRoute: true)

        // 1. Non-precise wheel mouse is ignored.
        let wheelEvents = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: false, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 120),
            context: eligible
        )
        #expect(wheelEvents.isEmpty)
        #expect(!tracker.isTracking)

        // 2. Momentum inertia reaching top never triggers.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .none, momentumPhase: .began, deltaX: 0, deltaY: 50),
            context: eligible
        )
        let momentumEvents = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .none, momentumPhase: .changed, deltaX: 0, deltaY: 120),
            context: eligible
        )
        #expect(momentumEvents.isEmpty)
        #expect(!tracker.isTracking)

        // 3. Gesture beginning while scrolled down (atTop == false) never triggers even if atTop becomes true mid-gesture.
        let notAtTop = PullToRefreshContext(atTop: false, isRefreshing: false, isDialogOpen: false, isAllowedRoute: true)
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: notAtTop
        )
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 120),
            context: eligible
        )
        let midScrollEnd = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .ended, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(!midScrollEnd.contains(.didTriggerRefresh))

        // 4. Horizontal swipe cancels tracking (preserves Back/Forward trackpad swipe).
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 40),
            context: eligible
        )
        #expect(tracker.isTracking)
        let horizCancel = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 30, deltaY: 5),
            context: eligible
        )
        #expect(horizCancel == [.stateChanged(.idle)])
        #expect(!tracker.isTracking)

        // 5. Blocked on auth routes, open dialogs, or active refresh.
        let blockedContexts = [
            PullToRefreshContext(atTop: true, isRefreshing: true, isDialogOpen: false, isAllowedRoute: true),
            PullToRefreshContext(atTop: true, isRefreshing: false, isDialogOpen: true, isAllowedRoute: true),
            PullToRefreshContext(atTop: true, isRefreshing: false, isDialogOpen: false, isAllowedRoute: false),
        ]
        for ctx in blockedContexts {
            _ = tracker.observe(
                ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
                context: ctx
            )
            #expect(!tracker.isTracking)
        }
    }

    @Test("PullToRefreshTracker arms once at 600pt, disarms below 480pt, ignores short pulls, and fires refresh once on release")
    func pullTrackerArmHysteresisAndRelease() {
        var tracker = PullToRefreshTracker()
        let eligible = PullToRefreshContext(atTop: true, isRefreshing: false, isDialogOpen: false, isAllowedRoute: true)

        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(tracker.isTracking)

        // Short accidental pull to 380pt -> must NOT arm.
        let at380 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 380),
            context: eligible
        )
        #expect(!at380.contains(.didArm))
        #expect(!tracker.isArmed)

        // Pull back to 300pt -> the ring is only half full.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: -80),
            context: eligible
        )
        #expect(!tracker.isArmed)
        #expect(abs(tracker.visualState.progress - 0.5) < 0.001)

        // Pull another 300pt (total 600pt) -> ring full, arms ONCE.
        let at600 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 300),
            context: eligible
        )
        #expect(at600.contains(.didArm))
        #expect(tracker.isArmed)
        #expect(tracker.visualState.progress == 1)

        // Pulling further to 720pt does NOT re-fire .didArm.
        let at720 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 120),
            context: eligible
        )
        #expect(!at720.contains(.didArm))
        #expect(tracker.isArmed)

        // Pull back to 520pt -> stays armed due to 480pt hysteresis.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: -200),
            context: eligible
        )
        #expect(tracker.isArmed)

        // Pull back to 460pt (< 480pt) -> disarms.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: -60),
            context: eligible
        )
        #expect(!tracker.isArmed)

        // Releasing while disarmed does NOT refresh.
        let disarmedEnd = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .ended, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(!disarmedEnd.contains(.didTriggerRefresh))

        // Fresh pull to 640pt + release -> fires .didTriggerRefresh ONCE and resets.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 640),
            context: eligible
        )
        let triggered = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .ended, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(triggered.filter { $0 == .didTriggerRefresh }.count == 1)
        #expect(!tracker.isTracking)
        #expect(!tracker.isArmed)
        #expect(tracker.distance == 0)
    }

    @Test("Sideways swipes anywhere move the columns: the direction locks per gesture, momentum follows, and pages keep vertical scrolling")
    func sidewaysScrollRouting() {
        typealias R = SidewaysScrollRouter
        // A horizontal swipe: columns for the whole gesture and its momentum, even if it drifts vertical.
        var router = R()
        #expect(router.route(.gesture(.began, dx: -12, dy: 2), canScrollColumns: true) == .columns)
        #expect(router.route(.gesture(.changed, dx: -3, dy: 9), canScrollColumns: true) == .columns)
        #expect(router.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: true) == .columns)
        #expect(router.route(.momentum(dx: -8, dy: 0), canScrollColumns: true) == .columns)
        #expect(router.route(.momentum(dx: 0, dy: 0), canScrollColumns: true) == .columns)

        // A vertical swipe stays with the page, even if it later turns sideways.
        #expect(router.route(.gesture(.began, dx: 1, dy: -10), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.changed, dx: -20, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.momentum(dx: 0, dy: -30), canScrollColumns: true) == .page)

        // Diagonal movement that is not clearly sideways stays with the page.
        #expect(router.route(.gesture(.began, dx: 10, dy: 8), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: true) == .page)

        // Touch-down and a still first event reach the page; the first movement decides, and the page
        // then also gets the gesture's end so it is not left mid-gesture.
        #expect(router.route(.gesture(.mayBegin, dx: 0, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.began, dx: 0, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.changed, dx: 15, dy: 1), canScrollColumns: true) == .columns)
        #expect(router.route(.gesture(.changed, dx: 4, dy: 0), canScrollColumns: true) == .columns)
        #expect(router.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: true) == .columnsAndPage)

        // A touch that never moves ends on the page.
        #expect(router.route(.gesture(.mayBegin, dx: 0, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: true) == .page)
        #expect(router.route(.momentum(dx: 5, dy: 0), canScrollColumns: true) == .page)

        // When every column fits there is nothing to scroll: sideways swipes stay with the page.
        var fits = R()
        #expect(fits.route(.gesture(.began, dx: -12, dy: 0), canScrollColumns: false) == .page)
        #expect(fits.route(.gesture(.changed, dx: -12, dy: 0), canScrollColumns: false) == .page)
        #expect(fits.route(.gesture(.ended, dx: 0, dy: 0), canScrollColumns: false) == .page)

        // Mouse wheels decide per event: Shift+scroll or a tilt wheel moves the columns.
        var wheel = R()
        #expect(wheel.route(.wheel(dx: 0, dy: -3), canScrollColumns: true) == .page)
        #expect(wheel.route(.wheel(dx: -3, dy: 0), canScrollColumns: true) == .columns)
        #expect(wheel.route(.wheel(dx: -3, dy: 0), canScrollColumns: false) == .page)
        #expect(!R.isSideways(dx: 0, dy: 0))
    }
}
