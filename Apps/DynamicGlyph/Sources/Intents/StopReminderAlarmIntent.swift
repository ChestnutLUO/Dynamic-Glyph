import AppIntents
import Foundation

/// The system stop action, including a dismissal that runs in the
/// background. Only the separate Open Ingress action opens the game.
struct StopReminderAlarmIntent: LiveActivityIntent {
    static let title = LocalizedStringResource("Stop")
    static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("Reminder alarm"))
    var alarmID: String

    init() {}

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await ReminderScheduler.dismissAlarm(alarmID)
        return .result()
    }
}
