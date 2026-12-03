import Foundation
import Testing
@testable import MinimalXCore

@Suite("Dock Badge and Notification Alert Tracker")
struct NotificationAlertTrackerTests {
    @Test("XPageTitle parses unread counts, lower-bound plus markers, and 99+ cap")
    func unreadCountParsing() {
        #expect(XPageTitle.unreadCount(fromTitle: "(4) Home / X") == XUnreadCount(value: 4, isLowerBound: false))
        #expect(XPageTitle.unreadCount(fromTitle: "(4) Home / X")?.badgeText == "4")
        #expect(XPageTitle.unreadCount(fromTitle: "(20+) Home / X") == XUnreadCount(value: 20, isLowerBound: true))
        #expect(XPageTitle.unreadCount(fromTitle: "(20+) Home / X")?.badgeText == "20+")
        #expect(XPageTitle.unreadCount(fromTitle: "(120) Home / X") == XUnreadCount(value: 120, isLowerBound: false))
        #expect(XPageTitle.unreadCount(fromTitle: "(120) Home / X")?.badgeText == "99+")
        #expect(XPageTitle.unreadCount(fromTitle: "(0) Home / X") == nil)
        #expect(XPageTitle.unreadCount(fromTitle: "Home / X") == nil)
        #expect(XPageTitle.unreadCount(fromTitle: "") == nil)
        #expect(XPageTitle.unreadCount(fromTitle: nil) == nil)
    }

    @Test("Aggregate unread picks the highest count across columns and ignores blank titles")
    func aggregateUnreadAcrossColumns() {
        let blank = NotificationAlertTracker.aggregateUnread(from: [nil, "", "   "])
        #expect(blank.hasLoadedTitle == false)
        #expect(blank.dockBadgeLabel == nil)

        let zero = NotificationAlertTracker.aggregateUnread(from: ["Home / X", "Notifications / X"])
        #expect(zero.hasLoadedTitle == true)
        #expect(zero.unread == nil)
        #expect(zero.dockBadgeLabel == nil)

        let mixed = NotificationAlertTracker.aggregateUnread(from: ["Home / X", "(3) Home / X", "(5) Home / X", ""])
        #expect(mixed.hasLoadedTitle == true)
        #expect(mixed.unread == XUnreadCount(value: 5, isLowerBound: false))
        #expect(mixed.dockBadgeLabel == "5")

        let lowerBoundTie = NotificationAlertTracker.aggregateUnread(from: ["(20) Home / X", "(20+) Home / X"])
        #expect(lowerBoundTie.unread == XUnreadCount(value: 20, isLowerBound: true))
        #expect(lowerBoundTie.dockBadgeLabel == "20+")
    }

    @Test("Startup grace suppresses hydration alerts and subsequent increases fire count-only alerts")
    func startupGraceAndIncreases() {
        var tracker = NotificationAlertTracker(startupGrace: 6.0)
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

        // Initial blank-to-loaded hydration (0 -> 4 inside startup grace) never alerts.
        #expect(tracker.observe(unread: nil, now: t0, alertsEnabled: true) == nil)
        #expect(tracker.observe(unread: XUnreadCount(value: 4), now: t0.addingTimeInterval(2.0), alertsEnabled: true) == nil)
        #expect(tracker.lastKnownCount == 4)

        // After grace expires, unchanged or lower counts never alert.
        #expect(tracker.observe(unread: XUnreadCount(value: 4), now: t0.addingTimeInterval(10.0), alertsEnabled: true) == nil)
        #expect(tracker.observe(unread: XUnreadCount(value: 2), now: t0.addingTimeInterval(12.0), alertsEnabled: true) == nil)

        // Single increase emits singular alert text.
        let single = tracker.observe(unread: XUnreadCount(value: 3), now: t0.addingTimeInterval(20.0), alertsEnabled: true)
        #expect(single == NotificationAlertEvent(addedCount: 1, totalCount: 3))
        #expect(single?.title == "New Notification")
        #expect(single?.body == "1 new notification")

        // Multi-item jump emits plural alert text.
        let plural = tracker.observe(unread: XUnreadCount(value: 6), now: t0.addingTimeInterval(35.0), alertsEnabled: true)
        #expect(plural == NotificationAlertEvent(addedCount: 3, totalCount: 6))
        #expect(plural?.title == "New Notifications")
        #expect(plural?.body == "3 new notifications")

        // Clearing notifications and getting a new one fires again.
        #expect(tracker.observe(unread: nil, now: t0.addingTimeInterval(40.0), alertsEnabled: true) == nil)
        let afterClear = tracker.observe(unread: XUnreadCount(value: 1), now: t0.addingTimeInterval(55.0), alertsEnabled: true)
        #expect(afterClear == NotificationAlertEvent(addedCount: 1, totalCount: 1))
    }

    @Test("Disabling alerts tracks count silently so re-enabling does not fire a stale alert")
    func disablingAlertsTracksSilently() {
        var tracker = NotificationAlertTracker(startupGrace: 5.0)
        let t0 = Date(timeIntervalSinceReferenceDate: 2_000)

        #expect(tracker.observe(unread: nil, now: t0, alertsEnabled: true) == nil)
        #expect(tracker.observe(unread: XUnreadCount(value: 3), now: t0.addingTimeInterval(10.0), alertsEnabled: false) == nil)
        #expect(tracker.lastKnownCount == 3)

        // Turning alerts back on at the same count emits nothing; a fresh increase alerts only for the new delta.
        #expect(tracker.observe(unread: XUnreadCount(value: 3), now: t0.addingTimeInterval(15.0), alertsEnabled: true) == nil)
        let next = tracker.observe(unread: XUnreadCount(value: 4), now: t0.addingTimeInterval(20.0), alertsEnabled: true)
        #expect(next == NotificationAlertEvent(addedCount: 1, totalCount: 4))

        // Reset restarts startup grace cleanly (e.g., after Clear Local Session).
        tracker.reset()
        #expect(tracker.lastKnownCount == nil)
        #expect(tracker.observe(unread: nil, now: t0.addingTimeInterval(30.0), alertsEnabled: true) == nil)
        #expect(tracker.observe(unread: XUnreadCount(value: 5), now: t0.addingTimeInterval(32.0), alertsEnabled: true) == nil)
    }
}
