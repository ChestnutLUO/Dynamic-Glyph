import Foundation
import UserNotifications

/// Shared notification centre delegate for the app.
///
/// Installed once at launch so independent features (recording-limit warnings,
/// long-cooldown reminders) do not overwrite each other's delegate or suppress
/// one another's foreground banners.
final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = AppNotificationDelegate()

    /// `ReminderScheduler.notificationPrefix`, which belongs to the main actor.
    private static let longCooldownPrefix = "long-cooldown."

    private static let foregroundPrefixes = [
        "recording-limit.",
        longCooldownPrefix,
    ]

    func install(on center: UNUserNotificationCenter = .current()) {
        center.delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        return Self.foregroundPrefixes.contains(where: { id.hasPrefix($0) })
            ? [.banner, .list, .sound]
            : []
    }

    /// A tap on a long cooldown's notification leaves the request the
    /// alarm's Open Ingress button leaves, which the home screen answers once
    /// the app is in front, also on a cold launch. Any other tap only opens
    /// the app, as before. The completion-handler form, because iOS wants
    /// the handler called on the main thread, which the async form does not
    /// promise.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let opensIngress = Self.opensIngress(identifier: response.notification.request.identifier,
                                             action: response.actionIdentifier)
        Task { @MainActor in
            if opensIngress { ReminderIngressInbox.shared.post() }
            completionHandler()
        }
    }

    /// The notification itself tapped, not dismissed or answered by another
    /// action.
    static func opensIngress(identifier: String, action: String) -> Bool {
        action == UNNotificationDefaultActionIdentifier && identifier.hasPrefix(longCooldownPrefix)
    }
}
