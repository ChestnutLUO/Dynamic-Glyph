import Foundation
import GlyphRecognition

/// Choices the player makes once and expects to find again on the next launch.
///
/// Screen recording is deliberately not here: recording the whole display is a
/// consent decision for one session, not a setting.
struct AppPreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var showsFloatingWindow: Bool {
        get { bool("display.floatingWindow", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "display.floatingWindow") }
    }

    var showsLiveActivity: Bool {
        get { bool("display.liveActivity", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "display.liveActivity") }
    }

    /// Whether the Dynamic Island keeps the system's update animation. Off by
    /// default: on a phone it slid the compact Island on every update.
    var animatesIslandUpdates: Bool {
        get { bool("display.liveActivity.animatesUpdates", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "display.liveActivity.animatesUpdates") }
    }

    /// Show on the Island: whether the Dynamic Island leaves a hack's Glyphs
    /// out while the floating window is open. Glyphs and countdown by
    /// default, and for any value this build does not know.
    var islandDisplayMode: IslandDisplayMode {
        get {
            defaults.string(forKey: "display.liveActivity.islandMode").flatMap(IslandDisplayMode.init(rawValue:))
                ?? .standard
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "display.liveActivity.islandMode") }
    }

    /// Whether the next hack's countdown is shown, in the floating window and
    /// the Dynamic Island, and a portal's cooldown alerts before it ends. On
    /// by default. Reading the game's countdowns does not depend on it.
    var showsNextHackReminder: Bool {
        get { bool("display.nextHackReminder", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "display.nextHackReminder") }
    }

    /// Whether the next hack reminder alerts before a portal's cooldown
    /// ends, which opens the Dynamic Island with a sound. On by default.
    /// Off, the countdown and its orange last seconds still show.
    var nextHackReminderAlerts: Bool {
        get { bool("display.nextHackReminder.alerts", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "display.nextHackReminder.alerts") }
    }

    /// The leads offered, in seconds before a portal's cooldown ends.
    static let nextHackReminderLeads = [3, 5, 10, 15]
    static let defaultNextHackReminderLead = 5

    /// One of `nextHackReminderLeads`; anything else stored reads as the default.
    var nextHackReminderLead: Int {
        get {
            let stored = defaults.integer(forKey: "display.nextHackReminder.lead")
            return Self.nextHackReminderLeads.contains(stored) ? stored : Self.defaultNextHackReminderLead
        }
        nonmutating set { defaults.set(newValue, forKey: "display.nextHackReminder.lead") }
    }

    /// Long-cooldown reminders, apart from the next hack reminder: off until
    /// the player turns them on, so no update asks for a permission by
    /// itself.
    var remindsLongCooldowns: Bool {
        get { bool("reminders.longCooldown", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "reminders.longCooldown") }
    }

    /// "When found": Always remind unless the player chose otherwise, and for
    /// anything this build does not know.
    var longCooldownMode: LongCooldownMode {
        get {
            defaults.string(forKey: "reminders.longCooldown.whenFound").flatMap(LongCooldownMode.init(rawValue:))
                ?? .always
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "reminders.longCooldown.whenFound") }
    }

    /// "Remind by": a notification unless the player chose an alarm.
    var longCooldownMethod: ReminderMethod {
        get {
            defaults.string(forKey: "reminders.longCooldown.method").flatMap(ReminderMethod.init(rawValue:))
                ?? .notification
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "reminders.longCooldown.method") }
    }

    /// The long-cooldown notification's sound: the iPhone's own unless the
    /// player chose a bundled one.
    var longCooldownSound: ReminderSound {
        get {
            defaults.string(forKey: "reminders.longCooldown.sound").flatMap(ReminderSound.init(rawValue:))
                ?? .standard
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "reminders.longCooldown.sound") }
    }

    /// Long-cooldown notifications as Time Sensitive, which can pass a Focus
    /// when iOS allows it. Off by default: they are plain active
    /// notifications.
    var longCooldownTimeSensitive: Bool {
        get { bool("reminders.longCooldown.timeSensitive", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "reminders.longCooldown.timeSensitive") }
    }

    /// Show long cooldowns: the drone's timer on the displays while five
    /// minutes or more are left. Off by default, and applies only while
    /// long-cooldown reminders are on.
    var showsLongCooldowns: Bool {
        get { bool("display.longCooldowns", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "display.longCooldowns") }
    }

    /// The long cooldowns' groups still to end and what became of each, for
    /// the reminder list after a relaunch. Unreadable data reads as none.
    var longCooldownClusters: [LongCooldownCluster] {
        get {
            guard let data = defaults.data(forKey: "reminders.longCooldown.groups") else { return [] }
            return (try? JSONDecoder().decode([LongCooldownCluster].self, from: data)) ?? []
        }
        nonmutating set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: "reminders.longCooldown.groups")
            } else if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "reminders.longCooldown.groups")
            }
        }
    }

    /// How the floating window draws the next hack countdown. Anything else
    /// stored reads as the standard style.
    var floatingCountdownStyle: FloatingCountdownStyle {
        get {
            defaults.string(forKey: "display.nextHackReminder.windowStyle")
                .flatMap(FloatingCountdownStyle.init(rawValue:)) ?? .standard
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "display.nextHackReminder.windowStyle") }
    }

    /// Whether a session leaves its logs and screenshots in the app's folder.
    /// The language Ingress shows, as the player chose it; nil reads it
    /// automatically. Ingress has its own language setting, apart from iOS.
    var gameLanguage: GameLanguage? {
        get { defaults.string(forKey: "game.language").flatMap(GameLanguage.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "game.language") }
    }

    /// The player's faction, set in Settings; nil until set. Only Resistance
    /// and Enlightened can be chosen. Stamped on each record as it is made,
    /// so changing it never changes what earlier hacks say.
    var playerFaction: PortalFaction? {
        get { defaults.string(forKey: "game.playerFaction").flatMap(PortalFaction.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "game.playerFaction") }
    }

    /// The language automatic reading last found, where the next capture starts.
    var detectedGameLanguage: GameLanguage? {
        get { defaults.string(forKey: "game.detectedLanguage").flatMap(GameLanguage.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "game.detectedLanguage") }
    }

    /// Off until the player asks for it: they include pictures of the screen.
    var savesSessionDiagnostics: Bool {
        get { bool("diagnostics.saveSessions", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "diagnostics.saveSessions") }
    }

    /// Whether a session reads the game's result screen after each hack. Off
    /// means no result text recognition runs at all.
    var readsHackResults: Bool {
        get { bool("results.read", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "results.read") }
    }

    /// Whether results read this way are kept after the app closes. Separate
    /// from session logs: a result holds no pictures of the screen.
    var keepsHackResults: Bool {
        get { bool("results.keep", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "results.keep") }
    }

    /// Whether kept results older than 90 days are deleted. On by default;
    /// the player may keep them for good.
    var limitsResultAge: Bool {
        get { bool("results.limitAge", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "results.limitAge") }
    }

    /// Whether at most 1,000 hacks and 1,000 drops are kept. On by default;
    /// the player may keep every one.
    var limitsResultCount: Bool {
        get { bool("results.limitCount", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "results.limitCount") }
    }

    /// The newest hack and drop this iPhone deleted by age or count, so
    /// Statistics knows the oldest day kept may be partial after a limit is
    /// turned off.
    var resultsTrimmedThrough: HackResultStore.Trim {
        get {
            HackResultStore.Trim(hacks: date("results.trimmedHacksThrough"),
                                 drops: date("results.trimmedDropsThrough"))
        }
        nonmutating set {
            defaults.set(newValue.hacks?.timeIntervalSinceReferenceDate, forKey: "results.trimmedHacksThrough")
            defaults.set(newValue.drops?.timeIntervalSinceReferenceDate, forKey: "results.trimmedDropsThrough")
        }
    }

    /// Whether saved results are mirrored to the player's private iCloud. Off
    /// until the player asks: results otherwise never leave the phone.
    var syncsHackResults: Bool {
        get { bool("results.iCloudSync", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "results.iCloudSync") }
    }

    /// The Glyph assistance switch as the player left it. It takes effect
    /// only while a Glyph list is loaded (`GlyphAssistance.isInEffect`); off,
    /// or with no list, capture reads only the item panels after each hack.
    var assistsGlyphs: Bool {
        get { bool("capture.assistsGlyphs", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "capture.assistsGlyphs") }
    }

    /// Set once a Glyph list has loaded on this install, so only the first
    /// one turns Glyph assistance on.
    var hasLoadedGlyphList: Bool {
        get { bool("capture.glyphList.hasLoaded", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "capture.glyphList.hasLoaded") }
    }

    /// Set once this install has run the Glyph assistance opt-in migration.
    var migratedGlyphAssistanceOptIn: Bool {
        get { bool("capture.glyphList.optInMigrated", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "capture.glyphList.optInMigrated") }
    }

    /// The switch and the opt-in markers together, read and written as one.
    var glyphAssistance: GlyphAssistance {
        get {
            GlyphAssistance(preferred: assistsGlyphs, hasLoadedList: hasLoadedGlyphList,
                            migrated: migratedGlyphAssistanceOptIn)
        }
        nonmutating set {
            // Written only when changed: an untouched switch stays unset, and
            // so keeps following its default.
            if newValue.preferred != assistsGlyphs { assistsGlyphs = newValue.preferred }
            hasLoadedGlyphList = newValue.hasLoadedList
            migratedGlyphAssistanceOptIn = newValue.migrated
        }
    }

    /// Whether a session reads the item panels after each hack. A tester
    /// feature: it works only while session logs are kept.
    var readsGearDrops: Bool {
        get { bool("results.gear.read", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "results.gear.read") }
    }

    /// Whether gear reading keeps a picture of each item panel, title hidden,
    /// in the session's logs. On by default: checking a reading needs them.
    var savesGearPictures: Bool {
        get { bool("results.gear.pictures", default: true) }
        nonmutating set { defaults.set(newValue, forKey: "results.gear.pictures") }
    }

    /// Asks iOS to keep the floating window out of screenshots and screen
    /// recordings.
    var protectsFloatingWindowFromCapture: Bool {
        get { bool("pip.preventsCapture", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "pip.preventsCapture") }
    }

    /// Whether a recording saved to Photos includes the device's sound.
    var recordsSoundInPhotosRecording: Bool {
        get { bool("recording.photos.includesSound", default: false) }
        nonmutating set { defaults.set(newValue, forKey: "recording.photos.includesSound") }
    }

    /// Phase 1 power saving, read when a capture starts. A tester switch in
    /// Diagnostics, so one build can compare the pipeline with and without it.
    static let powerSavingKey = "diagnostics.powerSavingPhase1"
    var powerSaving: Bool {
        get { bool(Self.powerSavingKey, default: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.powerSavingKey) }
    }

    /// Power saving as a capture uses it. The switch exists only where the
    /// tester tools do (`toolsAvailable`: Debug, the Simulator, TestFlight);
    /// elsewhere, as in an App Store build, it is always on, so a `false`
    /// stored by a TestFlight install can't carry over unseen.
    static func effectivePowerSaving(stored: Bool, toolsAvailable: Bool) -> Bool {
        stored || !toolsAvailable
    }

    /// Which engine runs a capture's pixel steps, read when a capture starts.
    /// Set by Settings' Old or New (`RecognitionEngineSelection`) or by
    /// Diagnostics' picker; a stored choice always wins over the default.
    static let recognitionEngineKey = "diagnostics.recognitionEngine"
    /// The engine of a player who never chose one: C++, with
    /// `defaultRecognitionCuts`. Also the default of the views that store
    /// the choice.
    static let defaultRecognitionEngine = RecognitionEngineChoice.cpp
    var recognitionEngine: RecognitionEngineChoice {
        get {
            defaults.string(forKey: Self.recognitionEngineKey).flatMap(RecognitionEngineChoice.init(rawValue:))
                ?? Self.defaultRecognitionEngine
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.recognitionEngineKey) }
    }

    /// Which arm of the logic layer (tracker, sessions, schedules, parsers)
    /// a capture runs, read when it starts. Beside the engine, which reads
    /// the pixels; set with it by Settings, or alone in Diagnostics.
    static let recognitionLogicKey = "diagnostics.recognitionLogic"
    /// Swift: the logic the default engine and cuts were measured with on
    /// phones. The C++ logic is not expected to save power.
    static let defaultRecognitionLogic = RecognitionLogicChoice.swift
    var recognitionLogic: RecognitionLogicChoice {
        get {
            defaults.string(forKey: Self.recognitionLogicKey).flatMap(RecognitionLogicChoice.init(rawValue:))
                ?? Self.defaultRecognitionLogic
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.recognitionLogicKey) }
    }

    /// The power cuts the engine runs with, read when a capture starts. Stored
    /// as the cuts' names; one this build doesn't know is ignored. A stored
    /// list wins over the default, an empty one too: a tester who turned
    /// every cut off keeps them off.
    static let recognitionCutsKey = "diagnostics.recognitionCuts"
    /// The cuts of a player who never set them, with the C++ engine: the arm
    /// measured on an iPhone 13 mini, 30.1 CPU seconds per movie
    /// minute against 33.3 for the Swift engine without cuts, reading the same
    /// Glyphs, slots and bonuses over 14 hacks; `headerStillSkip`, which on
    /// that phone took a Simplified Chinese recording from 28.9 to 23.9 CPU
    /// seconds per movie minute with the same sequences and results;
    /// `planeGate`, which on that phone read the same sequences and results
    /// with no measurable change in CPU time, while footer label renders fell
    /// from about 1,630 to 504 per run and command band renders from 1,523
    /// to 980: Core Image work on the graphics processor; `gearLeanRead`,
    /// which on that phone took the same recording from 24.3 to 23.6 CPU
    /// seconds per movie minute and its gear passes from 908 to 374 per run,
    /// with the same sequences, results and gear; and `headerVisualCache` and
    /// `commandNoticeCache`, which on two iPhone 13 minis (7 cuts against 9
    /// cuts) cut header reads from ~590 to 375 on the
    /// Simplified Chinese recording and ~670 to 497 on English, command reads
    /// from 67 to 11 (Chinese) and 45 to 19 (English), and lowered one phone's
    /// Simplified Chinese CPU from 28.9/28.0 to 24.3/23.9 CPU seconds per
    /// movie minute (~15% saving) with identical sequences, results and gear
    /// across all 16 trials, while the other phone's Chinese and both English
    /// runs showed no measurable CPU difference. Measured on
    /// recording benchmarks (CPU seconds only, not yet in live game capture);
    /// `headerCoverSkip` and `resultStageGate` stay off by default.
    static let defaultRecognitionCuts: Set<RecognitionCut> = [.directPlanes, .lazyImage, .huntBand, .huntHalf,
                                                               .planeGate, .headerStillSkip, .gearLeanRead,
                                                               .headerVisualCache, .commandNoticeCache]
    /// Historical snapshots that earlier builds wrote to `recognitionCutsKey`
    /// when a player chose Settings' `New (C++)` before `.new` cleared the key.
    static let legacyDefaultRecognitionCuts: [Set<RecognitionCut>] = [
        [.directPlanes, .lazyImage, .huntBand, .huntHalf],
        [.directPlanes, .lazyImage, .huntBand, .huntHalf, .headerStillSkip],
        [.directPlanes, .lazyImage, .huntBand, .huntHalf, .planeGate, .headerStillSkip],
        [.directPlanes, .lazyImage, .huntBand, .huntHalf, .planeGate, .headerStillSkip, .gearLeanRead],
    ]
    static let recognitionCutsMigrationVersionKey = "diagnostics.recognitionCutsMigrationVersion"
    static let currentRecognitionCutsMigrationVersion = 1

    var recognitionCuts: Set<RecognitionCut> {
        get {
            // Nothing stored, or something that is not a list of names.
            guard let names = defaults.stringArray(forKey: Self.recognitionCutsKey) else {
                return Self.defaultRecognitionCuts
            }
            return Set(names.compactMap(RecognitionCut.init(rawValue:)))
        }
        nonmutating set { defaults.set(newValue.sorted().map(\.rawValue), forKey: Self.recognitionCutsKey) }
    }

    /// Clears any stored cut list so this install follows `defaultRecognitionCuts`
    /// across future updates instead of freezing a version-specific snapshot.
    func resetRecognitionCutsToDefault() {
        defaults.removeObject(forKey: Self.recognitionCutsKey)
    }

    /// One-time migration for players who tapped `New (C++)` on an earlier
    /// build, which stored that build's 4/5/6/7-cut list verbatim and would
    /// otherwise drift into `Custom (see Diagnostics)` after an update. Leaves
    /// `Old (Swift)`, non-default engine/logic choices, and explicit custom
    /// Diagnostics combinations untouched, and never re-runs once applied so
    /// testers who later toggle cuts off keep their choice.
    func migrateLegacyRecognitionCutsIfNeeded() {
        guard defaults.integer(forKey: Self.recognitionCutsMigrationVersionKey)
            < Self.currentRecognitionCutsMigrationVersion else { return }
        defaults.set(Self.currentRecognitionCutsMigrationVersion, forKey: Self.recognitionCutsMigrationVersionKey)
        guard recognitionEngine == Self.defaultRecognitionEngine,
              recognitionLogic == Self.defaultRecognitionLogic,
              let names = defaults.stringArray(forKey: Self.recognitionCutsKey) else { return }
        let stored = Set(names.compactMap(RecognitionCut.init(rawValue:)))
        if Self.legacyDefaultRecognitionCuts.contains(stored) {
            resetRecognitionCutsToDefault()
        }
    }

    /// Colours the floating window's background by the analysis gate's mode.
    /// A TestFlight-only debug switch in Diagnostics, off until a tester asks.
    static let colorsFloatingWindowByModeKey = "diagnostics.floatingWindowModeColors"
    var colorsFloatingWindowByMode: Bool {
        get { bool(Self.colorsFloatingWindowByModeKey, default: false) }
        nonmutating set { defaults.set(newValue, forKey: Self.colorsFloatingWindowByModeKey) }
    }

    /// Raised when setup gains a page every player should see; anyone who
    /// finished an older version is shown it again.
    static let currentSetupVersion = 1

    /// The setup version the player last finished. Zero until setup reaches
    /// its last page: quitting partway shows it again on the next launch.
    var completedSetupVersion: Int {
        get { defaults.integer(forKey: "setup.completedVersion") }
        nonmutating set { defaults.set(newValue, forKey: "setup.completedVersion") }
    }

    var needsSetup: Bool { completedSetupVersion < Self.currentSetupVersion }

    /// The newest version whose What's New the player has seen, or that setup
    /// finished on. Nil for players who set up before What's New existed.
    var whatsNewLastSeenVersion: AppVersion? {
        get { defaults.string(forKey: "whatsNew.lastSeenVersion").flatMap(AppVersion.init) }
        nonmutating set { defaults.set(newValue?.description, forKey: "whatsNew.lastSeenVersion") }
    }

    /// The player's answer to "Does your iPhone have a Dynamic Island?", kept
    /// for when setup runs again. Nil until they have answered.
    var reportedDynamicIsland: Bool? {
        get { (defaults.object(forKey: "setup.reportedDynamicIsland") as? NSNumber)?.boolValue }
        nonmutating set {
            if let newValue { defaults.set(newValue, forKey: "setup.reportedDynamicIsland") }
            else { defaults.removeObject(forKey: "setup.reportedDynamicIsland") }
        }
    }

    /// `bool(forKey:)` reads a missing key as false, which would turn the
    /// floating window off for everyone who has never touched the switch.
    private func bool(_ key: String, default fallback: Bool) -> Bool {
        (defaults.object(forKey: key) as? NSNumber)?.boolValue ?? fallback
    }

    /// A moment stored as seconds since the reference date; nil when unset.
    private func date(_ key: String) -> Date? {
        (defaults.object(forKey: key) as? NSNumber).map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
    }
}
