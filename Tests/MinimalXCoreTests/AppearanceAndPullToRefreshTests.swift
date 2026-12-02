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

    @Test("Idle refresh fires only after 5 minutes of total inactivity; every action restarts the countdown; blocked attempts retry soon")
    func idleRefreshSchedule() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
        var schedule = IdleRefreshSchedule(now: t0)
        #expect(schedule.interval == 300)
        #expect(!schedule.isDue(now: t0.addingTimeInterval(299)))
        #expect(schedule.isDue(now: t0.addingTimeInterval(300)))

        // A scroll at 4:50 restarts the full 5 minutes.
        schedule.noteActivity(at: t0.addingTimeInterval(290))
        #expect(!schedule.isDue(now: t0.addingTimeInterval(300)))
        #expect(!schedule.isDue(now: t0.addingTimeInterval(589)))
        #expect(schedule.isDue(now: t0.addingTimeInterval(590)))
        #expect(schedule.delayUntilDue(now: t0.addingTimeInterval(500)) == 90)

        // Blocked (dialog, typing, media): retry after 30s, not a full interval.
        schedule.didAttemptRefresh(at: t0.addingTimeInterval(590), refreshed: false)
        #expect(!schedule.isDue(now: t0.addingTimeInterval(619)))
        #expect(schedule.isDue(now: t0.addingTimeInterval(620)))

        // Performed refresh restarts the full interval.
        schedule.didAttemptRefresh(at: t0.addingTimeInterval(620), refreshed: true)
        #expect(!schedule.isDue(now: t0.addingTimeInterval(919)))
        #expect(schedule.isDue(now: t0.addingTimeInterval(920)))

        // Activity after a blocked attempt restores the full interval.
        schedule.didAttemptRefresh(at: t0.addingTimeInterval(920), refreshed: false)
        schedule.noteActivity(at: t0.addingTimeInterval(925))
        #expect(!schedule.isDue(now: t0.addingTimeInterval(1224)))
        #expect(schedule.isDue(now: t0.addingTimeInterval(1225)))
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

    @Test("PullToRefreshTracker arms once at 150pt, disarms below 120pt, ignores short pulls, and fires refresh once on release")
    func pullTrackerArmHysteresisAndRelease() {
        var tracker = PullToRefreshTracker()
        let eligible = PullToRefreshContext(atTop: true, isRefreshing: false, isDialogOpen: false, isAllowedRoute: true)

        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(tracker.isTracking)

        // Short accidental pull to 95pt -> must NOT arm.
        let at95 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 95),
            context: eligible
        )
        #expect(!at95.contains(.didArm))
        #expect(!tracker.isArmed)

        // Pull another 55pt (total 150pt) -> arms ONCE.
        let at150 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 55),
            context: eligible
        )
        #expect(at150.contains(.didArm))
        #expect(tracker.isArmed)

        // Pulling further to 180pt does NOT re-fire .didArm.
        let at180 = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 30),
            context: eligible
        )
        #expect(!at180.contains(.didArm))
        #expect(tracker.isArmed)

        // Pull back to 130pt -> stays armed due to 120pt hysteresis.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: -50),
            context: eligible
        )
        #expect(tracker.isArmed)

        // Pull back to 115pt (< 120pt) -> disarms.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: -15),
            context: eligible
        )
        #expect(!tracker.isArmed)

        // Releasing while disarmed does NOT refresh.
        let disarmedEnd = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .ended, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        #expect(!disarmedEnd.contains(.didTriggerRefresh))

        // Fresh pull to 160pt + release -> fires .didTriggerRefresh ONCE and resets.
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .began, momentumPhase: .none, deltaX: 0, deltaY: 0),
            context: eligible
        )
        _ = tracker.observe(
            ScrollWheelSample(hasPreciseDeltas: true, phase: .changed, momentumPhase: .none, deltaX: 0, deltaY: 160),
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
}
