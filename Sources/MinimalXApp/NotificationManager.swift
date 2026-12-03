import AppKit
import MinimalXCore
import OSLog
import UserNotifications

/// Updates the Dock unread badge and posts count-only macOS notification alerts when X's unread count increases.
@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private static let logger = Logger(subsystem: "local.minimalx.app", category: "App")
    private static let alertIdentifier = "local.minimalx.unread"

    private var tracker = NotificationAlertTracker()
    private var didLogDeniedAuthorization = false

    /// Called when the user clicks a Minimal X notification alert.
    var onOpenNotifications: (() -> Void)?
    /// Returns true when the user is already viewing the Notifications tab in the frontmost Minimal X window.
    var isNotificationsTabVisibleInFrontWindow: (() -> Bool)?

    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    func start() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Updates the Dock icon badge from all open columns' titles and sends an alert when unread count rises.
    func updateUnread(titles: [String?], alertsEnabled: Bool) {
        let summary = NotificationAlertTracker.aggregateUnread(from: titles)
        let badge = summary.dockBadgeLabel
        if NSApp.dockTile.badgeLabel != badge {
            NSApp.dockTile.badgeLabel = badge
            NSApp.dockTile.display()
        }

        guard summary.hasLoadedTitle else { return }
        if let event = tracker.observe(unread: summary.unread, now: Date(), alertsEnabled: alertsEnabled) {
            postAlert(event)
        }
    }

    /// Clears the Dock badge and resets unread tracking (used after Clear Local Session).
    func resetSession() {
        tracker.reset()
        NSApp.dockTile.badgeLabel = nil
        NSApp.dockTile.display()
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.alertIdentifier])
    }

    private func postAlert(_ event: NotificationAlertEvent) {
        guard isBundledApp else { return }
        // If the user is actively looking at Notifications right now, skip the redundant alert banner.
        if NSApp.isActive && (isNotificationsTabVisibleInFrontWindow?() == true) {
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            let authorized: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                authorized = true
            case .notDetermined:
                do {
                    authorized = try await center.requestAuthorization(options: [.alert, .sound])
                } catch {
                    Self.logger.error("Notification permission request failed: \(error.localizedDescription, privacy: .public)")
                    return
                }
            case .denied:
                if !self.didLogDeniedAuthorization {
                    Self.logger.notice("Notification alerts are disabled in macOS System Settings")
                    self.didLogDeniedAuthorization = true
                }
                return
            @unknown default:
                return
            }

            guard authorized else { return }

            let content = UNMutableNotificationContent()
            content.title = event.title
            content.body = event.body
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: Self.alertIdentifier,
                content: content,
                trigger: nil
            )
            do {
                try await center.add(request)
                Self.logger.notice("Posted notification alert: \(event.body, privacy: .public)")
            } catch {
                Self.logger.error("Failed to post notification alert: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        await MainActor.run {
            if NSApp.isActive && (self.isNotificationsTabVisibleInFrontWindow?() == true) {
                return []
            }
            return [.banner, .sound]
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await MainActor.run {
            self.onOpenNotifications?()
        }
    }
}
