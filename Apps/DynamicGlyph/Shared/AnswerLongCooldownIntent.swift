import AppIntents

/// The `Remind me` and `No` buttons of a long cooldown's question, on the
/// Dynamic Island and the Lock Screen.
///
/// Compiled into the app and the widget extension both: the extension only
/// draws the buttons, and the system performs a Live Activity's intent in the
/// app's process, also while it runs in the background. There the answer goes to the handler the capture registered
/// (`LongCooldownAnswerInbox`), which schedules the reminder before this
/// returns. From a locked phone iOS asks for an unlock first, whatever the
/// intent's policy says: the probe's `.alwaysAllowed` changed nothing.
struct AnswerLongCooldownIntent: LiveActivityIntent {
    static let title = LocalizedStringResource("Answer a cooldown reminder",
                                               comment: "Name of the action behind the Remind me and No buttons of a long cooldown's question on the Dynamic Island. Not shown in Shortcuts.")
    /// Offered only as the question's buttons, not in Shortcuts or Spotlight.
    static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("Cooldown",
                                              comment: "Parameter of the Answer a cooldown reminder action: which cooldown the answer is for. Not shown in Shortcuts."))
    var clusterID: String

    @Parameter(title: LocalizedStringResource("Remind me",
                                              comment: "Parameter of the Answer a cooldown reminder action: whether the player asked to be reminded. Not shown in Shortcuts."))
    var remind: Bool

    init() {}

    init(clusterID: String, remind: Bool) {
        self.clusterID = clusterID
        self.remind = remind
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await LongCooldownAnswerInbox.handler?(clusterID, remind)
        return .result()
    }
}

/// Where the question's answer goes in the app's process. Empty in the widget
/// extension's, which never performs the intent, and before the capture is
/// set up.
@MainActor
enum LongCooldownAnswerInbox {
    static var handler: ((_ clusterID: String, _ remind: Bool) async -> Void)?
}
