import Foundation

/// Where Settings' Rate, Source code and Glyph Drop Stats rows go. All open
/// outside the app; nothing is sent from it.
enum RatingLinks {
    /// The App Store's write-a-review page for this app. Literals, so they
    /// always parse.
    static let writeReview = URL(string: "https://apps.apple.com/app/id6814911908?action=write-review")!
    static let sourceCode = URL(string: "https://github.com/ChestnutLUO/Dynamic-Glyph")!
    /// The website that collects gear exports players choose to submit, and
    /// shows everyone's totals.
    static let dropStatistics = URL(string: "https://stats.ingress.wiki")!
    /// Its page for submitting an export, for the gear export sheet.
    static let dropStatisticsSubmit = URL(string: "https://stats.ingress.wiki/#submit")!
    /// The website's own name, the same in every language.
    static let dropStatisticsName = "Glyph Drop Stats"
}
