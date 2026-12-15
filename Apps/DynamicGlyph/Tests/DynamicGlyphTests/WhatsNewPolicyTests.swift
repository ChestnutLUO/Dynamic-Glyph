import Foundation
import Testing

@Suite("What's New")
struct WhatsNewPolicyTests {
    private func version(_ text: String) throws -> AppVersion {
        try #require(AppVersion(text), "\(text) is a version")
    }

    private func release(_ text: String, parts: [WhatsNewItem.Part] = [.new]) throws -> WhatsNewRelease {
        WhatsNewRelease(version: try version(text), items: parts.enumerated().map { index, part in
            WhatsNewItem(id: "\(text)-\(index)", part: part, symbol: "star",
                         title: LocalizedStringResource(stringLiteral: "\(text) \(index)"))
        })
    }

    private func shown(lastSeen: String?, current: String, setupCompleted: Bool = true,
                       catalog: [WhatsNewRelease]) throws -> [String] {
        WhatsNewPolicy.releases(lastSeen: try lastSeen.map(version), current: try version(current),
                                setupCompleted: setupCompleted, catalog: catalog).map(\.version.description)
    }

    @Test("Versions compare by number, not as text, and trailing zeros do not count")
    func versions() throws {
        #expect(try version("1.3.10") > version("1.3.5"))
        #expect(try version("1.10") > version("1.9.9"))
        #expect(try version("1.3") == version("1.3.0"))
        #expect(try version("1.3.5") == AppVersion(1, 3, 5))
        #expect(try version("1.3.0").description == "1.3")
        for bad in ["", "?", "1.3b", "1..3", "-1.0"] {
            #expect(AppVersion(bad) == nil, "\(bad)")
        }
    }

    @Test("A fresh install sees nothing; an update to a version with an entry shows it once")
    func onceAfterUpdate() throws {
        let catalog = [try release("1.3.5")]
        #expect(try shown(lastSeen: nil, current: "1.3.5", setupCompleted: false, catalog: catalog).isEmpty,
                "setup covers it")
        #expect(try shown(lastSeen: "1.3", current: "1.3.5", catalog: catalog) == ["1.3.5"])
        #expect(try shown(lastSeen: "1.3.5", current: "1.3.5", catalog: catalog).isEmpty, "the same version again")
        #expect(try shown(lastSeen: "1.3.5", current: "1.3.6", catalog: catalog).isEmpty, "a version with no entry")
        #expect(try shown(lastSeen: "1.3", current: "1.3.1", catalog: catalog).isEmpty, "never a later version's")
    }

    @Test("Players who set up before What's New existed see only what the catalog holds up to now")
    func noSavedValue() throws {
        let catalog = [try release("1.3.5"), try release("1.4")]
        #expect(try shown(lastSeen: nil, current: "1.3.5", catalog: catalog) == ["1.3.5"])
        #expect(try shown(lastSeen: nil, current: "1.3.1", catalog: catalog).isEmpty)
    }

    @Test("Skipped versions are merged, newest first")
    func skipped() throws {
        let catalog = [try release("1.3.5"), try release("1.3.10"), try release("1.4")]
        #expect(try shown(lastSeen: "1.3", current: "1.4", catalog: catalog) == ["1.4", "1.3.10", "1.3.5"])
        #expect(try shown(lastSeen: "1.3.5", current: "1.4", catalog: catalog) == ["1.4", "1.3.10"])
    }

    @Test("A version with only improvements or fixes still shows; one with nothing does not")
    func partsOnly() throws {
        let catalog = [try release("1.3.5", parts: [.fix]), try release("1.3.6", parts: [.improvement]),
                       try release("1.3.7", parts: [])]
        #expect(try shown(lastSeen: "1.3", current: "1.3.7", catalog: catalog) == ["1.3.6", "1.3.5"])
        let latest = WhatsNewPolicy.latest(current: try version("1.3.7"), catalog: catalog)
        #expect(latest?.version.description == "1.3.6", "Settings offers the newest with something in it")
        #expect(WhatsNewPolicy.latest(current: try version("1.3.1"), catalog: catalog) == nil)
        #expect(WhatsNewPolicy.latest(current: nil, catalog: catalog) == nil)
    }

    @Test("The catalog: versions in order, each with something in it, ids unique, and the first is 1.3.5")
    func catalog() throws {
        let releases = WhatsNewCatalog.releases
        #expect(releases.first?.version == AppVersion(1, 3, 5))
        #expect(releases.map(\.version) == releases.map(\.version).sorted())
        for release in releases {
            #expect(!release.items.isEmpty)
            #expect(Set(release.items.map(\.id)).count == release.items.count, "\(release.version)")
            for item in release.items(.new) {
                #expect(item.body != nil, "\(item.id): a new feature's card says what it does")
            }
        }
        let hack = try #require(releases.first?.items.first { $0.setting == .nextHackReminder })
        #expect(hack.bodyWithoutIsland != nil, "the hack reminder card has a floating-window wording")
    }

    @Test("Every bundled reminder sound is in the app's resources; an alarm offers every sound but the ringtone")
    func sounds() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources/Resources/Sounds")
        #expect(ReminderSound.standard.fileName == nil && ReminderSound.ringtone.fileName == nil)
        // An alarm cannot play the ringtone: not offered, and the alarm sound in its place.
        #expect(ReminderSound.options(for: .alarm) == [.standard, .chime, .pulse, .bell])
        #expect(ReminderSound.options(for: .notification) == ReminderSound.allCases)
        #expect(ReminderSound.ringtone.resolved(for: .alarm) == .standard)
        #expect(ReminderSound.ringtone.resolved(for: .notification) == .ringtone)
        #expect(ReminderSound.allCases.allSatisfy { $0 == .ringtone || $0.resolved(for: .alarm) == $0 })
        for sound in ReminderSound.allCases {
            guard let name = sound.fileName else { continue }
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false)),
                    "\(name)")
        }
    }
}
