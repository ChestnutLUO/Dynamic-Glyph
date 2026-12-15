import AppIntents
import UniformTypeIdentifiers

/// Export Gear Records in Shortcuts: the gear CSV of `Docs/GEAR_EXPORT_FORMAT.md`
/// as a file for the shortcut's next action, without opening the app. The app
/// sends nothing anywhere and remembers nothing about what it handed over:
/// where the file goes is the shortcut's business.
///
/// No file when there is nothing to export, so a shortcut can stop on "has no
/// value" instead of sending a header line.
struct ExportGearRecordsIntent: AppIntent {
    static let title = LocalizedStringResource("Export Gear Records",
                                               comment: "Shortcuts: the action that returns the gear records as a CSV file, without opening the app.")
    static let description: IntentDescription? = IntentDescription(
        LocalizedStringResource("Returns the gear read after your hacks as a CSV file, oldest first. Records still being read are left for the next time. Nothing is sent anywhere.",
                                comment: "Shortcuts: what Export Gear Records does."))

    @Parameter(title: LocalizedStringResource("Since", comment: "Shortcuts, Export Gear Records: only records from this date and time on. Empty exports all records."),
               description: LocalizedStringResource("Only records from this date on. Leave empty for all records.",
                                                    comment: "Shortcuts, Export Gear Records: what the Since field does."))
    var since: Date?

    @Parameter(title: LocalizedStringResource("Maximum records", comment: "Shortcuts, Export Gear Records: the most records in one file. Empty means no limit."),
               description: LocalizedStringResource("The most records in the file, oldest first. Leave empty for no limit.",
                                                    comment: "Shortcuts, Export Gear Records: what the Maximum records field does."),
               inclusiveRange: (1, 100_000))
    var limit: Int?

    @Parameter(title: LocalizedStringResource("Maximum rows", comment: "Shortcuts, Export Gear Records: the most CSV rows in one file. Empty means no limit."),
               description: LocalizedStringResource("The most rows in the file. A record's rows are never split. Leave empty for no limit.",
                                                    comment: "Shortcuts, Export Gear Records: what the Maximum rows field does."),
               inclusiveRange: (1, 10_000_000))
    var rowLimit: Int?

    @Parameter(title: LocalizedStringResource("Page", comment: "Shortcuts, Export Gear Records: which file of a history sent in several files, counted from 1."),
               description: LocalizedStringResource("With a maximum set, the records are cut into files of that size: 1 is the oldest. To send a long history, ask for 1, 2, 3 and so on until no file comes back.",
                                                    comment: "Shortcuts, Export Gear Records: what the Page field does."),
               default: 1, inclusiveRange: (1, 100_000))
    var page: Int

    @Parameter(title: LocalizedStringResource("Include the hour", comment: "Gear export sheet and Shortcuts' Export Gear Records: whether each record's time is its hour, or only its date."),
               default: true)
    var includesHour: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Export gear records since \(\.$since)") {
            \.$limit
            \.$rowLimit
            \.$page
            \.$includesHour
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile?> {
        .result(value: Self.run(GearExportSelection(since: since, limit: limit, rowLimit: rowLimit, page: page), includesHour: includesHour))
    }

    /// Also run by the debug page.
    @MainActor
    static func run(_ selection: GearExportSelection, includesHour: Bool, now: Date = Date()) -> IntentFile? {
        selection.file(from: CaptureEngine.sharedResults, includesHour: includesHour, now: now).map {
            IntentFile(data: $0.data, filename: $0.fileName, type: .commaSeparatedText)
        }
    }
}
