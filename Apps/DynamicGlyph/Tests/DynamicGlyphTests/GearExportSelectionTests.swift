import Foundation
import Testing
import GlyphRecognition

@MainActor
@Suite("Gear export from Shortcuts: which records are taken")
struct GearExportSelectionTests {
    private let base = Date(timeIntervalSince1970: 1_790_983_200)
    /// Long after every record below, so only what a test sets is unsettled.
    private var later: Date { base.addingTimeInterval(86_400) }

    private func hack(_ id: Int, at seconds: TimeInterval, closed: Bool = true, gear: Bool = true,
                      readable: Bool = true) -> HackResultRecord {
        let summary = HackResultSummary(captureSessionID: 1, hackID: id, state: closed ? .complete : .partial,
                                        isClosed: closed, closeReason: closed ? "panelLeft" : nil,
                                        hackingBonus: nil, speedBonus: nil, slots: [])
        var record = HackResultRecord(id: "l/1/\(id)", date: base.addingTimeInterval(seconds),
                                      summary: readable ? summary : nil)
        if gear {
            record.gear = HackGearAttachment(captureSessionID: 1, hackID: id, reading: .notRead(reason: "timeout"))
        }
        return record
    }

    private func drop(_ id: Int, at seconds: TimeInterval, readable: Bool = true) -> GearDropRecord {
        let summary = GearDropSummary(groupID: id, startedAt: 10, closedAt: 14, closeReason: "panelLeft", hackID: nil,
                                      association: .noWaitingHack, panels: [])
        return GearDropRecord(id: "l/1/drop-\(id)", date: base.addingTimeInterval(seconds),
                              drop: readable ? GearDrop(captureSessionID: 1, summary: summary) : nil)
    }

    @Test("With no date and no limit every settled record is taken")
    func everything() {
        let chosen = GearExportSelection().choose(records: [hack(2, at: 20), hack(1, at: 10)],
                                                  drops: [drop(1, at: 15)], now: later)
        #expect(Set(chosen.records.map(\.id)) == ["l/1/1", "l/1/2"])
        #expect(chosen.drops.map(\.id) == ["l/1/drop-1"])
        #expect(chosen.unsettled == 0)
        #expect(chosen.beyondLimit == 0)
    }

    @Test("Since takes the record at that moment and later ones, hacks and drops alike")
    func since() {
        let selection = GearExportSelection(since: base.addingTimeInterval(20))
        let chosen = selection.choose(records: [hack(1, at: 19.9), hack(2, at: 20), hack(3, at: 30)],
                                      drops: [drop(1, at: 10), drop(2, at: 25)], now: later)
        #expect(chosen.records.map(\.id) == ["l/1/2", "l/1/3"])
        #expect(chosen.drops.map(\.id) == ["l/1/drop-2"])
    }

    @Test("A limit takes the oldest records, hacks and drops in one order, and counts the rest")
    func limit() {
        let selection = GearExportSelection(limit: 3)
        let chosen = selection.choose(records: [hack(4, at: 40), hack(1, at: 10), hack(3, at: 30)],
                                      drops: [drop(2, at: 20), drop(5, at: 50)], now: later)
        #expect(chosen.records.map(\.id) == ["l/1/1", "l/1/3"])
        #expect(chosen.drops.map(\.id) == ["l/1/drop-2"])
        #expect(chosen.beyondLimit == 2)
    }

    /// A hack whose gear reading has `items` items in one panel.
    private func hack(_ id: Int, at seconds: TimeInterval, items: Int) -> HackResultRecord {
        var record = hack(id, at: seconds)
        let entries = (0..<items).map {
            GearDropEntry(column: $0 % 2, row: $0 / 2, item: "Resonator", levelState: .known, level: 5, quantity: 1,
                          rarity: nil, multiplied: nil)
        }
        let summary = GearDropSummary(groupID: id, startedAt: 10, closedAt: 14, closeReason: "panelLeft", hackID: id,
                                      association: .ordered,
                                      panels: [.init(stage: .portal, entries: entries, partial: false)])
        record.gear = HackGearAttachment(captureSessionID: 1, hackID: id, reading: .read(summary))
        return record
    }

    @Test("Pages of a record limit walk a history in files that neither overlap nor leave a gap, then nothing")
    func pages() {
        let records = (1...7).map { hack($0, at: Double($0)) }
        var seen: [String] = []
        for page in 1...4 {
            let chosen = GearExportSelection(limit: 3, page: page).choose(records: records.reversed(), drops: [],
                                                                          now: later)
            if page == 4 { #expect(chosen.isEmpty) }
            #expect(chosen.beyondLimit == max(0, 7 - page * 3), "page \(page)")
            seen += chosen.records.map(\.id)
        }
        #expect(seen == (1...7).map { "l/1/\($0)" })
    }

    @Test("A record that joins at the newest end between two files moves nothing already sent")
    func pagesWhileRecordsArrive() {
        let first = GearExportSelection(limit: 2).choose(records: [hack(1, at: 1), hack(2, at: 2), hack(3, at: 3)],
                                                         drops: [], now: later)
        let second = GearExportSelection(limit: 2, page: 2)
            .choose(records: [hack(1, at: 1), hack(2, at: 2), hack(3, at: 3), hack(4, at: 4)], drops: [], now: later)
        #expect(first.records.map(\.id) == ["l/1/1", "l/1/2"])
        #expect(second.records.map(\.id) == ["l/1/3", "l/1/4"])
    }

    @Test("A row limit ends a page before the record that would pass it, and the next page starts there")
    func rowPages() {
        // Rows: 4, 3, 5, 1 (no reading), 6.
        let records = [hack(1, at: 1, items: 4), hack(2, at: 2, items: 3), hack(3, at: 3, items: 5), hack(4, at: 4),
                       hack(5, at: 5, items: 6)]
        var pages: [[String]] = []
        for page in 1...4 {
            let selection = GearExportSelection(limit: 3, rowLimit: 8, page: page)
            let chosen = selection.choose(records: records, drops: [], now: later)
            pages.append(chosen.records.map(\.id))
            guard !chosen.isEmpty else { continue }
            let file = GearExport.make(GearExport.Snapshot(records: chosen.records, drops: chosen.drops,
                                                           exporterVersion: "1.0", exporterBuild: "1"),
                                       options: GearExport.Options())
            #expect(file.counts.rows <= 8, "page \(page): \(file.counts.rows) rows")
        }
        #expect(pages == [["l/1/1", "l/1/2"], ["l/1/3", "l/1/4"], ["l/1/5"], []])
    }

    @Test("A record with more rows than the limit goes alone instead of stopping every page after it")
    func oversizedRecord() {
        let records = [hack(1, at: 1, items: 2), hack(2, at: 2, items: 9), hack(3, at: 3, items: 2)]
        let pages = (1...4).map {
            GearExportSelection(rowLimit: 4, page: $0).choose(records: records, drops: [], now: later).records.map(\.id)
        }
        #expect(pages == [["l/1/1"], ["l/1/2"], ["l/1/3"], []])
    }

    @Test("With no limit there is one page")
    func onePage() {
        let records = [hack(1, at: 1), hack(2, at: 2)]
        #expect(GearExportSelection(page: 1).choose(records: records, drops: [], now: later).records.count == 2)
        #expect(GearExportSelection(page: 2).choose(records: records, drops: [], now: later).isEmpty)
    }

    @Test("The rows counted for a page are the rows the file has, for every kind of reading")
    func rowCountMatchesFile() {
        var unread = hack(4, at: 4)
        unread.gear = nil
        unread.gearUnreadable = true
        let emptyPanel = GearDropSummary(groupID: 9, startedAt: 10, closedAt: 14, closeReason: "panelLeft", hackID: nil,
                                         association: .noWaitingHack,
                                         panels: [.init(stage: .portal, entries: [], partial: true),
                                                  .init(stage: .bonus, entries: [
                                                    GearDropEntry(column: 0, row: 0, item: "Power Cube",
                                                                  levelState: .known, level: 5, quantity: 1,
                                                                  rarity: nil, multiplied: nil)], partial: false)])
        let records = [hack(1, at: 1, items: 4), hack(2, at: 2), hack(3, at: 3, items: 1), unread]
        let drops = [drop(1, at: 5), GearDropRecord(id: "l/1/drop-9", date: base.addingTimeInterval(6),
                                                    drop: GearDrop(captureSessionID: 1, summary: emptyPanel))]
        let file = GearExport.make(GearExport.Snapshot(records: records, drops: drops, exporterVersion: "1.0",
                                                       exporterBuild: "1"), options: GearExport.Options())
        // 4 + 1 (not read) + 1 + 1 (unsupported) + 1 (no panels) + 2 (an empty panel and one item).
        #expect(file.counts.rows == 10)
        let selection = GearExportSelection(rowLimit: 10)
        #expect(selection.choose(records: records, drops: drops, now: later).beyondLimit == 0)
        #expect(GearExportSelection(rowLimit: 9).choose(records: records, drops: drops, now: later).beyondLimit == 1)
    }

    @Test("A hack still being read, or whose portal level is awaited, is left out and does not use up the limit")
    func stillRead() {
        var awaited = hack(2, at: 20)
        awaited.portalLevelAwaited = true
        let selection = GearExportSelection(limit: 2)
        let chosen = selection.choose(records: [hack(1, at: 10, closed: false), awaited, hack(3, at: 30), hack(4, at: 40)],
                                      drops: [], now: later)
        #expect(chosen.records.map(\.id) == ["l/1/3", "l/1/4"])
        #expect(chosen.unsettled == 2)
        #expect(chosen.beyondLimit == 0)
    }

    @Test("A hack with no gear is left out until ten minutes old; with gear it goes at once")
    func gearPatience() {
        let records = [hack(1, at: 0, gear: false), hack(2, at: 1)]
        let early = GearExportSelection().choose(records: records, drops: [],
                                                 now: base.addingTimeInterval(GearExportSelection.gearPatience - 1))
        #expect(early.records.map(\.id) == ["l/1/2"])
        #expect(early.unsettled == 1)
        let late = GearExportSelection().choose(records: records, drops: [],
                                                now: base.addingTimeInterval(GearExportSelection.gearPatience))
        #expect(late.records.map(\.id) == ["l/1/1", "l/1/2"])
        #expect(late.unsettled == 0)
    }

    @Test("Gear saved in a format this build can't read will not change: its hack is settled")
    func unreadableGear() {
        var record = hack(1, at: 0, gear: false)
        record.gearUnreadable = true
        let chosen = GearExportSelection().choose(records: [record], drops: [], now: base.addingTimeInterval(1))
        #expect(chosen.records.map(\.id) == ["l/1/1"])
    }

    @Test("Records in a format this build can't read are never taken and never counted")
    func unreadableRecords() {
        let selection = GearExportSelection(limit: 1)
        let chosen = selection.choose(records: [hack(1, at: 10, readable: false), hack(2, at: 20)],
                                      drops: [drop(1, at: 5, readable: false)], now: later)
        #expect(chosen.records.map(\.id) == ["l/1/2"])
        #expect(chosen.drops.isEmpty)
        #expect(chosen.unsettled == 0)
        #expect(chosen.beyondLimit == 0)
    }

    @Test("Nothing in range is empty")
    func empty() {
        let chosen = GearExportSelection(since: later).choose(records: [hack(1, at: 10)], drops: [drop(1, at: 5)],
                                                              now: later)
        #expect(chosen.isEmpty)
    }

    /// The record ids in a file's rows, in order, each once.
    private func recordIDs(_ file: GearExport.File) -> [String] {
        var ids: [String] = []
        for line in String(decoding: file.data, as: UTF8.self).components(separatedBy: "\r\n").dropFirst()
        where !line.isEmpty {
            let id = line.components(separatedBy: ",")[1]
            if ids.last != id { ids.append(id) }
        }
        return ids
    }

    @Test("Records saved by an earlier launch are exported from the store alone, with no screen or engine")
    func fromStoreAfterRelaunch() throws {
        let suite = "dynamicglyph-export-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        let store = HackResultStore(container: try HackResultStore.makeContainer(inMemory: true))
        var time = base
        let capturing = HackResults(preferences: preferences, store: store, now: { time })
        for id in 1...3 {
            time = base.addingTimeInterval(Double(id) * 60)
            capturing.receive(HackResultSummary(captureSessionID: 1, hackID: id, state: .complete, isClosed: true,
                                                closeReason: "panelLeft", hackingBonus: nil, speedBonus: nil,
                                                slots: []))
            capturing.receiveGear(HackGearAttachment(captureSessionID: 1, hackID: id,
                                                     reading: .notRead(reason: "timeout")))
        }
        let saved = try store.records().sorted { $0.date < $1.date }
        #expect(saved.count == 3)

        // What a shortcut's run finds when the app was not open: the store,
        // read by results nobody else made.
        let relaunched = HackResults(preferences: preferences, store: store, now: { time })
        let all = try #require(GearExportSelection().file(from: relaunched, includesHour: true, now: time))
        #expect(recordIDs(all) == saved.map { GearExport.recordID(kind: .hack, key: $0.id) })
        let later = try #require(GearExportSelection(since: saved[1].date, limit: 1)
            .file(from: relaunched, includesHour: false, now: time))
        #expect(recordIDs(later) == [GearExport.recordID(kind: .hack, key: saved[1].id)])
        #expect(GearExportSelection(limit: 3, page: 2).file(from: relaunched, includesHour: true, now: time) == nil)
    }

    @Test("What is taken makes a file with exactly those records, oldest first")
    func file() {
        let chosen = GearExportSelection(limit: 2).choose(records: [hack(2, at: 20), hack(1, at: 10), hack(3, at: 30)],
                                                          drops: [], now: later)
        let file = GearExport.make(GearExport.Snapshot(records: chosen.records, drops: chosen.drops,
                                                       exporterVersion: "1.0", exporterBuild: "1"),
                                   options: GearExport.Options())
        #expect(file.counts.hacks == 2)
        #expect(file.counts.inProgress == 0)
        let ids = String(decoding: file.data, as: UTF8.self).components(separatedBy: "\r\n").dropFirst()
            .filter { !$0.isEmpty }.map { $0.components(separatedBy: ",")[1] }
        #expect(ids == [GearExport.recordID(kind: .hack, key: "l/1/1"), GearExport.recordID(kind: .hack, key: "l/1/2")])
    }
}
