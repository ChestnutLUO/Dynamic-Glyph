import Foundation

/// A version number compared part by part, so 1.3.10 comes after 1.3.5 and
/// 1.3 is 1.3.0.
struct AppVersion: Comparable, Hashable, CustomStringConvertible, Sendable {
    /// Without trailing zeros.
    let parts: [Int]

    /// Nil for anything but whole numbers between dots, such as "?" or "1.3b".
    init?(_ text: String) {
        var parts: [Int] = []
        for piece in text.split(separator: ".", omittingEmptySubsequences: false) {
            guard let number = Int(piece), number >= 0 else { return nil }
            parts.append(number)
        }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        guard !parts.isEmpty else { return nil }
        self.parts = parts
    }

    /// A version written in code, such as the catalog's.
    init(_ major: Int, _ minor: Int, _ patch: Int = 0) {
        var parts = [major, minor, patch]
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) {
            let left = index < lhs.parts.count ? lhs.parts[index] : 0
            let right = index < rhs.parts.count ? rhs.parts[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    var description: String { parts.map(String.init).joined(separator: ".") }
}

/// One line of a version's What's New.
struct WhatsNewItem: Identifiable, Sendable {
    enum Part: CaseIterable, Sendable {
        /// A card with a symbol, a sentence or two, and its setting.
        case new
        /// A line for a change players notice with nothing to set.
        case improvement
        case fix
    }

    /// The feature's own setting, shown on its card, writing the same
    /// preference Settings does.
    enum Setting: Sendable {
        case longCooldownReminders
        case nextHackReminder
        case islandDisplayMode
    }

    /// Who the line is for.
    enum Audience: Sendable {
        case everyone
        /// Players using the Dynamic Island and the floating window.
        case islandAndWindow
    }

    let id: String
    let part: Part
    let symbol: String
    let title: LocalizedStringResource
    var body: LocalizedStringResource? = nil
    /// The body for a player not using the Dynamic Island, when it differs.
    var bodyWithoutIsland: LocalizedStringResource? = nil
    var setting: Setting? = nil
    var audience: Audience = .everyone
}

struct WhatsNewRelease: Identifiable, Sendable {
    let version: AppVersion
    let items: [WhatsNewItem]

    var id: AppVersion { version }

    func items(_ part: WhatsNewItem.Part) -> [WhatsNewItem] {
        items.filter { $0.part == part }
    }
}

/// Every version's What's New, written when its release commit is chosen.
/// A version with nothing a player would notice has no entry.
enum WhatsNewCatalog {
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(version: AppVersion(1, 3, 5), items: [
            WhatsNewItem(id: "longCooldownReminders", part: .new, symbol: "alarm",
                         title: LocalizedStringResource("Long cooldown reminders",
                                                        comment: "What's New card title: reminders when a long cooldown, such as the drone's, ends."),
                         body: LocalizedStringResource("When the drone's cooldown or a burned-out portal's reset is long, an alarm or a notification can tell you the moment it ends, even after you stop sharing your screen. Off until you set it up.",
                                                       comment: "What's New card for long cooldown reminders."),
                         setting: .longCooldownReminders),
            WhatsNewItem(id: "nextHackReminder", part: .new, symbol: "timer",
                         title: LocalizedStringResource("Next hack reminder",
                                                        comment: "Settings: the row, page title and switch for showing the next hack's countdown and alerting before a portal's cooldown ends."),
                         body: LocalizedStringResource("After a hack, the Dynamic Island counts down the portal's cooldown and opens with a sound just before it ends.",
                                                       comment: "What's New card for the next hack reminder, for a player using the Dynamic Island. Never mention notifications: the reminder is not one."),
                         bodyWithoutIsland: LocalizedStringResource("After a hack, the floating window counts down the portal's cooldown, and its last seconds turn orange.",
                                                                    comment: "What's New card for the next hack reminder, for a player not using the Dynamic Island. Never mention notifications: the reminder is not one."),
                         setting: .nextHackReminder),
            WhatsNewItem(id: "islandCountdownOnly", part: .new, symbol: "rectangle.topthird.inset.filled",
                         title: LocalizedStringResource("Countdown only on the Island",
                                                        comment: "What's New card title: the Dynamic Island can show only the countdown while the floating window is open."),
                         body: LocalizedStringResource("While the floating window is open, the Dynamic Island can show just the countdown.",
                                                       comment: "What's New card for the Island's Countdown only mode."),
                         setting: .islandDisplayMode, audience: .islandAndWindow),
            WhatsNewItem(id: "simplerScreens", part: .improvement, symbol: "sparkles",
                         title: LocalizedStringResource("Simpler screens, with fewer repeated controls and explanations.",
                                                        comment: "What's New, improvements: a line about the app's screens.")),
            WhatsNewItem(id: "statisticsLabels", part: .fix, symbol: "chart.bar",
                         title: LocalizedStringResource("Statistics chart labels no longer crowd together on long time ranges.",
                                                        comment: "What's New, fixes: a line about the Statistics chart.")),
        ]),
    ]
}

/// Which What's New a launch shows. Pure, so every case can be tested.
enum WhatsNewPolicy {
    /// What the first launch of `current` shows, newest first: every release
    /// after `lastSeen`, up to `current`. Nothing before setup is finished:
    /// setup offers the same choices, and finishing it marks `current` seen.
    /// A player who finished setup before What's New existed has no
    /// `lastSeen`, and sees every release up to `current`; the catalog begins
    /// at 1.3.5.
    static func releases(lastSeen: AppVersion?, current: AppVersion?, setupCompleted: Bool,
                         catalog: [WhatsNewRelease]) -> [WhatsNewRelease] {
        guard setupCompleted, let current else { return [] }
        return catalog
            .filter { release in release.version <= current && lastSeen.map { release.version > $0 } ?? true }
            .filter { !$0.items.isEmpty }
            .sorted { $0.version > $1.version }
    }

    /// The newest release up to `current`, for Settings' entry.
    static func latest(current: AppVersion?, catalog: [WhatsNewRelease]) -> WhatsNewRelease? {
        guard let current else { return nil }
        return catalog.filter { $0.version <= current && !$0.items.isEmpty }.max { $0.version < $1.version }
    }
}
