import Foundation
import GlyphRecognition

/// Which records an unattended export takes (`ExportGearRecordsIntent`): the
/// settled ones from `since` on, oldest first, cut into pages of at most
/// `limit` records and `rowLimit` rows, and of those pages the one asked for.
///
/// Nobody looks at the file before it goes wherever the shortcut sends it, so
/// a record that can still change is left for a later run: a hack still being
/// read, and a young hack whose gear hasn't come, which would go out with
/// blank item columns and be told apart from its later self only by them.
struct GearExportSelection: Equatable {
    /// Records the app received at this moment or later; nil takes all.
    var since: Date?
    /// The most records to take, hacks and drops together; nil takes all.
    var limit: Int?
    /// The most CSV rows to take, not counting the header; nil takes all. A
    /// record is never split, so one with more rows than this goes alone.
    var rowLimit: Int?
    /// Which page, from 1. A shortcut sending a long history in several
    /// files asks for page 1, 2, 3… and stops at the first that is empty.
    /// Pages are filled from the oldest record on and records only join at
    /// the newest end while it runs, so the files neither overlap nor leave
    /// a gap, save for an older record another iPhone syncs in between two
    /// of them. It needs no count of what the earlier files held, which the
    /// shortcut could not know once a row limit cuts a page short.
    var page = 1

    /// How long a hack with no gear is left out. Gear comes within seconds
    /// of the result while capture runs and never after it stops; a hack
    /// captured with gear reading off has none, and goes out this late.
    static let gearPatience: TimeInterval = 10 * 60

    struct Chosen: Equatable {
        var records: [HackResultRecord] = []
        var drops: [GearDropRecord] = []
        /// Left for a later run: still being read, or gear that may come.
        var unsettled = 0
        /// Settled, in range, and on later pages.
        var beyondLimit = 0

        var isEmpty: Bool { records.isEmpty && drops.isEmpty }
    }

    func choose(records: [HackResultRecord], drops: [GearDropRecord], now: Date) -> Chosen {
        var chosen = Chosen()
        var settled: [(date: Date, key: String, rows: Int, hack: HackResultRecord?, drop: GearDropRecord?)] = []
        for record in records where inRange(record.date) {
            // A format this build can't read is never in a file.
            guard let summary = record.summary else { continue }
            guard summary.isClosed, !record.portalLevelAwaited, Self.gearIsSettled(record, now: now) else {
                chosen.unsettled += 1
                continue
            }
            var reading: GearDropSummary?
            if case .read(let summary)? = record.gear?.reading { reading = summary }
            settled.append((record.date, record.id, GearExport.rowCount(reading), record, nil))
        }
        for record in drops where inRange(record.date) {
            guard let drop = record.drop else { continue }
            settled.append((record.date, record.id, GearExport.rowCount(drop.summary), nil, record))
        }
        // The file's own order, so a page ends at a moment in time.
        settled.sort { ($0.date, $0.key) < ($1.date, $1.key) }
        var start = 0, end = 0
        for _ in 0..<max(1, page) {
            start = end
            var rows = 0
            while end < settled.count {
                let fitsRecords = limit.map { end - start < $0 } ?? true
                let fitsRows = rowLimit.map { rows + settled[end].rows <= $0 } ?? true
                // A page always takes one record, or a record too large for
                // the limits would stop every page after it.
                guard end == start || (fitsRecords && fitsRows) else { break }
                rows += settled[end].rows
                end += 1
            }
        }
        let taken = settled[start..<end]
        chosen.beyondLimit = settled.count - end
        chosen.records = taken.compactMap(\.hack)
        chosen.drops = taken.compactMap(\.drop)
        return chosen
    }

    /// The file for what `results` holds now, or nil with nothing to export.
    /// It needs no screen and no capture engine: only the results, which
    /// read their store when made.
    @MainActor
    func file(from results: HackResults, includesHour: Bool, now: Date) -> GearExport.File? {
        let chosen = choose(records: results.records, drops: results.drops, now: now)
        guard !chosen.isEmpty else { return nil }
        return GearExport.make(GearExport.Snapshot(records: chosen.records, drops: chosen.drops),
                               options: GearExport.Options(timePrecision: includesHour ? .hour : .day),
                               exportedAt: now)
    }

    private func inRange(_ date: Date) -> Bool {
        since.map { date >= $0 } ?? true
    }

    static func gearIsSettled(_ record: HackResultRecord, now: Date) -> Bool {
        record.gear != nil || record.gearUnreadable || now.timeIntervalSince(record.date) >= gearPatience
    }
}
