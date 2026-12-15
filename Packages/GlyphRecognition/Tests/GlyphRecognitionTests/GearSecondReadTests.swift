import Foundation
import Testing
@testable import GlyphRecognition

/// A panel's second read follows the first that found it after 0.1 s, not
/// 0.2 s, so a panel tapped away after four 20-fps frames still gets the two
/// agreeing reads 0.1 s apart its rows need. The spacings are the app's
/// unconstrained ones: a 0.1-s lane and a 0.2-s gear interval. Frames come
/// every 0.05 s and a read ends before the next frame, as in a gear report
/// (reads of 39 to 77 ms).
@Suite("A gear panel's second read")
struct GearSecondReadTests {
    static let portal = GearDropPanelBounds(top: 0.286, bottom: 0.383)
    static let bonus = GearDropPanelBounds(top: 0.318, bottom: 0.451)

    /// Runs frames `0..<panels.count` and returns the times of the gear reads.
    /// `found` says whether a read of that frame's panel finds a title.
    static func reads(_ panels: [GearDropPanelBounds?], found: (Int) -> Bool = { _ in true },
                      minimumInterval: Double = 0.1, gearInterval: Double = 0.2,
                      pace: GameTextSchedule.Pace? = nil) -> [Int] {
        var schedule = GameTextSchedule()
        var frames: [Int] = []
        for (index, bounds) in panels.enumerated() {
            let time = Double(index) * 0.05
            _ = schedule.observeGearPanel(bounds, at: time, previousPanelUnconfirmed: false)
            if let request = schedule.take(at: time, panelCandidate: false, resultEligible: false,
                                           minimumInterval: minimumInterval, gearCandidate: bounds != nil,
                                           readsHeader: false, gearInterval: gearInterval, gearPanelPace: pace) {
                #expect(request.mode == .gear)
                frames.append(index)
                schedule.finish(request, panelPresent: found(index))
            }
        }
        return frames
    }

    @Test("A Bonus panel on screen for four frames after the portal panel is read twice, 0.1 s apart")
    func shortBonusPanel() {
        // The portal panel for ten frames, the Bonus panel for four, then the map.
        let panels = Array(repeating: Optional(Self.portal), count: 10)
            + Array(repeating: Optional(Self.bonus), count: 4) + Array(repeating: nil, count: 6)
        let reads = Self.reads(panels)
        let onBonus = reads.filter { (10..<14).contains($0) }
        #expect(onBonus == [10, 12], "\(reads)")
    }

    /// The lane and the tracker together over frames at `times`, a panel of
    /// one row showing on each: the rows the closed group kept, and the
    /// times read.
    static func kept(times: [Double]) -> (rows: Int, reads: [Double]) {
        var schedule = GameTextSchedule(), tracker = GearDropTracker()
        let entry = GearDropEntry(column: 0, row: 0, item: "Resonator", levelState: .known, level: 7,
                                  quantity: 3, multiplied: false)
        var pending: (GameTextSchedule.Request, GearDropFrameEvidence)?
        var groups: [GearDropSummary] = [], reads: [Double] = []
        let end = (times.last ?? 0) + 0.05
        for time in times + stride(from: end, through: end + 1, by: 0.05) {
            let shown = times.contains(time)
            if let (request, evidence) = pending {
                schedule.finish(request, panelPresent: true)
                if let closed = tracker.accept(evidence) { groups.append(closed) }
                pending = nil
            }
            _ = schedule.observeGearPanel(shown ? Self.bonus : nil, at: time, previousPanelUnconfirmed: false)
            if let closed = tracker.observe(at: time, panelCandidate: shown) { groups.append(closed) }
            if let request = schedule.take(at: time, panelCandidate: false, resultEligible: false,
                                           gearCandidate: shown, readsHeader: false) {
                reads.append(time)
                pending = (request, GearDropFrameEvidence(sourceTime: time, stage: .bonus, entries: [entry]))
            }
        }
        if let closed = tracker.finish(at: end + 1, reason: "test") { groups.append(closed) }
        return (groups.flatMap(\.panels).flatMap(\.entries).count, reads)
    }

    @Test("A four-frame panel keeps its row through the tracker, with frames on time and half a millisecond early")
    func jitterKeepsTheRow() {
        let onTime = Self.kept(times: [0, 0.05, 0.1, 0.15])
        #expect(onTime.rows == 1 && onTime.reads == [0, 0.1], "\(onTime)")
        // The third frame 0.0995 s after the first cannot count with it: the
        // early read waits for the fourth, 0.15 s after.
        let early = Self.kept(times: [0, 0.05, 0.0995, 0.15])
        #expect(early.rows == 1 && early.reads == [0, 0.15], "\(early)")
        let late = Self.kept(times: [0, 0.05, 0.1005, 0.15])
        #expect(late.rows == 1 && late.reads == [0, 0.1005], "\(late)")
    }

    @Test("A three-frame panel still keeps nothing: one read never counts")
    func threeFrames() {
        let short = Self.kept(times: [0, 0.05, 0.0995])
        #expect(short.rows == 0, "\(short)")
    }

    @Test("After its second read a panel keeps the 0.2-s cadence")
    func steadyPanel() {
        let reads = Self.reads(Array(repeating: Optional(Self.portal), count: 21))
        #expect(reads == [0, 2, 6, 10, 14, 18], "\(reads)")
    }

    @Test("A candidate the first read finds no panel in gets no early second read")
    func notAPanel() {
        let reads = Self.reads(Array(repeating: Optional(Self.portal), count: 9), found: { _ in false })
        #expect(reads == [0, 4, 8], "\(reads)")
    }

    @Test("Each new panel gets its own early second read")
    func everyPanel() {
        let panels = Array(repeating: Optional(Self.portal), count: 8)
            + Array(repeating: Optional(Self.bonus), count: 8)
        let reads = Self.reads(panels)
        #expect(reads == [0, 2, 6, 8, 10, 14], "\(reads)")
    }

    @Test("A constrained lane with a panel pace reads the second time after 0.1 s as well")
    func constrained() {
        let reads = Self.reads(Array(repeating: Optional(Self.portal), count: 13), minimumInterval: 0.2,
                               gearInterval: 0.4, pace: .init(minimumInterval: 0.1, gearInterval: 0.2))
        #expect(reads == [0, 2, 6, 10], "\(reads)")
    }

    @Test("A constrained lane whose panel is settled keeps its slow pace but for the second read")
    func constrainedSettled() {
        let reads = Self.reads(Array(repeating: Optional(Self.portal), count: 21), minimumInterval: 0.2,
                               gearInterval: 0.4)
        #expect(reads == [0, 2, 10, 18], "\(reads)")
    }
}
