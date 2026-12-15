import AppIntents
import Foundation

/// The Open Ingress button of a long cooldown's alarm. It opens the app,
/// which switches to the game, asking for screen sharing first when capture
/// isn't running (`ReminderIngressInbox`). A tap on the reminder's
/// notification leaves the same request.
///
/// A Live Activity intent because AlarmKit takes no other kind. The system
/// performs it in the app's process, launching the app when it is not
/// running, so the request may arrive before the home screen exists.
struct OpenIngressFromReminderIntent: LiveActivityIntent {
    static let title = LocalizedStringResource("Open Ingress from a reminder",
                                               comment: "Name of the action behind the Open Ingress button of a long cooldown's alarm. Not shown in Shortcuts.")
    /// Offered only as the alarm's button, not in Shortcuts or Spotlight.
    static let isDiscoverable = false
    /// Screen sharing's sheet and the switch to the game need the app in front.
    static let openAppWhenRun = true

    @Parameter(title: LocalizedStringResource("Reminder alarm",
                                              comment: "Parameter of the Open Ingress from a reminder action: which alarm's button was tapped. Not shown in Shortcuts."))
    var alarmID: String

    init() {}

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await ReminderScheduler.dismissAlarm(alarmID)
        ReminderIngressInbox.shared.post()
        return .result()
    }
}
