import Foundation
import Testing
import GlyphRecognitionImages
@testable import GlyphRecognition

/// Ingress awards a Speed Bonus only when every Glyph of the hack was drawn
/// correctly, so a final Speed Bonus above 0% settles each unread outcome as
/// accepted. The tracker applies it, so the summary, the comparison with the
/// input check and the results log all see the same outcomes
/// (Docs/RESULT_RECOGNITION.md, rule 7).
@Suite("A final Speed Bonus settles unread outcomes")
struct SpeedBonusOutcomeTests {
    let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 1), hackID: 1,
                                    glyphs: ["truth", "idea", "discover", "xm"])

    func frame(_ time: Double, stage: Int? = 3, hacking: Int? = 120, speed: Int? = 55,
               appearances: [ResultSlotAppearance]) -> ResultFrameEvidence {
        ResultFrameEvidence(context: context, sourceTime: time, panelPresent: true, stageIndex: stage,
                            hackingBonus: hacking, speedBonus: speed, appearances: appearances)
    }

    /// Five reads 0.1 s apart, enough to confirm every value they agree on.
    func reads(_ appearances: [ResultSlotAppearance], stage: Int? = 3, hacking: Int? = 120,
               speed: Int? = 55) -> HackResultTracker {
        var tracker = HackResultTracker(context: context)
        for i in 0..<5 {
            tracker.accept(frame(Double(i) * 0.1, stage: stage, hacking: hacking, speed: speed, appearances: appearances))
        }
        return tracker
    }

    /// What the results log's summary row says.
    func contradiction(_ result: HackResult) -> Bool? {
        result.diagnosticRow["speedBonusContradiction"] as? Bool
    }

    func event(_ kind: InputCheckEvent.Kind, slot: Int, id: Int, verdict: InputCheckVerdict = .matched) -> InputCheckEvent {
        let result = InputCheckResult(sessionID: context.sessionID, hackID: 1, slotIndex: slot, attemptID: id,
            expectedGlyph: GlyphID(context.glyphs[slot]!), verdict: verdict, reason: nil,
            sourceTime: Double(id), startTime: nil, liftTime: nil, samples: [])
        return InputCheckEvent(kind: kind, time: Double(id), hackID: 1, slotIndex: slot, attemptID: id,
                               reason: nil, result: kind == .started ? nil : result, edgeEvidence: [])
    }

    @Test("A final Speed Bonus above 0% makes one, several or all unread outcomes accepted",
          arguments: [[ResultSlotAppearance.gold, .gold, .gold, .unreadable],
                      [.gold, .unreadable, .gold, .unreadable],
                      [.unreadable, .unreadable, .unreadable, .unreadable]])
    func settlesUnread(_ appearances: [ResultSlotAppearance]) throws {
        var tracker = reads(appearances)
        #expect(tracker.result.finalSpeedBonus == 55)
        #expect(tracker.result.outcomes == [.accepted, .accepted, .accepted, .accepted])
        #expect(tracker.result.state == .complete)
        #expect(contradiction(tracker.result) == false)
        #expect(tracker.result.diagnosticRow["outcomes"] as? [String] == ["accepted", "accepted", "accepted", "accepted"])
        tracker.finish(at: 1, reason: "panelLeft")
        let closed = HackResultSummary(result: tracker.result, comparison: [])
        #expect(closed.isClosed && closed.state == .complete)
        #expect(closed.slots.map(\.outcome) == [.accepted, .accepted, .accepted, .accepted])
        #expect(try JSONDecoder().decode(HackResultSummary.self, from: JSONEncoder().encode(closed)) == closed)
    }

    @Test("A settled hack is saved, shown and logged exactly as one whose every outcome was read")
    func notMarkedApart() throws {
        var read = reads([.gold, .gold, .gold, .gold])
        var settled = reads([.gold, .gold, .gold, .unreadable])
        read.finish(at: 1, reason: "panelLeft")
        settled.finish(at: 1, reason: "panelLeft")
        let shown = HackResultSummary(result: read.result, comparison: [])
        let settledShown = HackResultSummary(result: settled.result, comparison: [])
        #expect(shown == settledShown)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(shown) == encoder.encode(settledShown))
        #expect(shown.headline == settledShown.headline)
        #expect(shown.accessibilityLabel(slot: 3) == settledShown.accessibilityLabel(slot: 3))
        #expect(NSDictionary(dictionary: read.result.diagnosticRow).isEqual(to: settled.result.diagnosticRow))
    }

    @Test("Outcomes all read from the screen are unchanged")
    func noneUnread() {
        let tracker = reads([.gold, .gold, .gold, .gold])
        #expect(tracker.result.outcomes == [.accepted, .accepted, .accepted, .accepted])
        #expect(tracker.result.state == .complete)
        #expect(contradiction(tracker.result) == false)
    }

    @Test("A Speed Bonus of 0%, one observed but never final, or none read settles nothing")
    func noAward() {
        let zero = reads([.gold, .gold, .gold, .unreadable], hacking: 90, speed: 0)
        #expect(zero.result.finalSpeedBonus == 0)
        #expect(zero.result.outcomes == [.accepted, .accepted, .accepted, .unknown] && zero.result.state == .partial)
        // The last slot's contour and name both unread: the final stage is
        // never verified, so its 55% stays an observed value.
        var observed = reads([.gold, .gold, .gold, .unreadable], stage: nil)
        observed.finish(at: 1, reason: "panelLeft")
        #expect(observed.result.finalSpeedBonus == nil && observed.result.observedSpeedBonus == 55)
        #expect(observed.result.outcomes == [.accepted, .accepted, .accepted, .unknown])
        #expect(observed.result.state == .partial)
        let missing = reads([.gold, .gold, .gold, .unreadable], speed: nil)
        #expect(missing.result.finalHackingBonus == 120 && missing.result.finalSpeedBonus == nil)
        #expect(missing.result.outcomes == [.accepted, .accepted, .accepted, .unknown])
        #expect(missing.result.state == .partial)
        for result in [zero.result, observed.result, missing.result] {
            #expect(contradiction(result) == false)
        }
    }

    @Test("A Glyph read as rejected is never changed; under a final Speed Bonus above 0% the contradiction is logged")
    func rejectedRead() {
        var tracker = reads([.gold, .magenta, .unreadable, .unreadable])
        #expect(tracker.result.finalSpeedBonus == 55)
        #expect(tracker.result.outcomes == [.accepted, .rejected, .unknown, .unknown])
        #expect(tracker.result.state == .partial)
        #expect(contradiction(tracker.result) == true)
        tracker.finish(at: 1, reason: "panelLeft")
        #expect(tracker.result.outcomes == [.accepted, .rejected, .unknown, .unknown])
        #expect(contradiction(tracker.result) == true)
        let summary = HackResultSummary(result: tracker.result, comparison: [])
        #expect(summary.slots.map(\.outcome) == [.accepted, .rejected, .unknown, .unknown])
        // At 0% the same reads are what the game shows: nothing to log.
        let zero = reads([.gold, .magenta, .unreadable, .unreadable], hacking: 30, speed: 0)
        #expect(zero.result.outcomes == [.accepted, .rejected, .unknown, .unknown])
        #expect(contradiction(zero.result) == false)
    }

    @Test("A Glyph read both ways counts as read rejected: nothing is settled and the contradiction is logged")
    func conflictedRead() {
        var tracker = HackResultTracker(context: context)
        for i in 0..<3 { tracker.accept(frame(Double(i) * 0.1, appearances: [.gold, .gold, .gold, .unreadable])) }
        #expect(tracker.result.outcomes == [.accepted, .accepted, .accepted, .accepted])
        for i in 3..<6 { tracker.accept(frame(Double(i) * 0.1, appearances: [.magenta, .gold, .gold, .unreadable])) }
        #expect(tracker.result.outcomes == [.unknown, .accepted, .accepted, .unknown])
        #expect(tracker.result.state == .partial)
        #expect(contradiction(tracker.result) == true)
    }

    @Test("A rejected read after the outcomes were settled takes the settled ones back and is logged")
    func lateRejection() {
        var tracker = reads([.gold, .unreadable, .gold, .unreadable])
        #expect(tracker.result.outcomes == [.accepted, .accepted, .accepted, .accepted])
        let revision = tracker.revision
        for i in 5..<8 { tracker.accept(frame(Double(i) * 0.1, appearances: [.gold, .unreadable, .gold, .magenta])) }
        #expect(tracker.result.outcomes == [.accepted, .unknown, .accepted, .rejected])
        #expect(contradiction(tracker.result) == true)
        #expect(tracker.revision > revision)
    }

    @Test("A final Speed Bonus reopened by a differing read takes its settled outcomes with it")
    func reopenedBonus() {
        var tracker = reads([.gold, .unreadable, .gold, .gold])
        #expect(tracker.result.outcomes[1] == .accepted)
        tracker.accept(frame(0.5, speed: 60, appearances: [.gold, .unreadable, .gold, .gold]))
        #expect(tracker.result.finalSpeedBonus == nil)
        #expect(tracker.result.outcomes[1] == .unknown && tracker.result.state == .partial)
        tracker.accept(frame(0.6, speed: 60, appearances: [.gold, .unreadable, .gold, .gold]))
        #expect(tracker.result.finalSpeedBonus == 60)
        #expect(tracker.result.outcomes[1] == .accepted && tracker.result.state == .complete)
    }

    @Test("The summary shown before the Speed Bonus was final is replaced by the settled one")
    func replacesEarlierSummary() {
        var tracker = HackResultTracker(context: context)
        var log = HackResultLog()
        func deliver() { log.record(HackResultSummary(result: tracker.result, comparison: [])) }
        // An earlier stage: the bonuses still climbing, the last slot unread.
        for i in 0..<3 {
            tracker.accept(frame(Double(i) * 0.1, stage: 2, hacking: 90, speed: nil,
                                 appearances: [.gold, .gold, .gold, .unreadable]))
            deliver()
        }
        #expect(log.entries.count == 1)
        #expect(log.entries[0].slots.map(\.outcome) == [.accepted, .accepted, .accepted, .unknown])
        #expect(log.entries[0].state == .partial)
        for i in 3..<6 {
            tracker.accept(frame(Double(i) * 0.1, appearances: [.gold, .gold, .gold, .unreadable]))
            deliver()
        }
        tracker.finish(at: 1, reason: "panelLeft")
        deliver()
        #expect(log.entries.count == 1)
        #expect(log.entries[0].isClosed && log.entries[0].state == .complete)
        #expect(log.entries[0].slots.map(\.outcome) == [.accepted, .accepted, .accepted, .accepted])
    }

    @Test("The comparison with the input check follows the settled outcome: agreement, or a disagreement the card warns about")
    func comparisonFollows() {
        var ledger = ValidatorResultComparison(context: context)
        ledger.accept([event(.started, slot: 0, id: 1), event(.finished, slot: 0, id: 1),
                       event(.started, slot: 1, id: 2), event(.finished, slot: 1, id: 2),
                       event(.started, slot: 2, id: 3), event(.finished, slot: 2, id: 3, verdict: .differs)])
        let appearances: [ResultSlotAppearance] = [.gold, .unreadable, .unreadable, .gold]
        let zero = reads(appearances, hacking: 120, speed: 0)
        #expect(ledger.compare(zero.result).map(\.status)
                    == [.agreement, .unknownGameOutcome, .unknownGameOutcome, .unknownAssociation])
        #expect(HackResultSummary(result: zero.result, comparison: ledger.compare(zero.result)).disagreementLines.isEmpty)
        let awarded = reads(appearances)
        let entries = ledger.compare(awarded.result)
        #expect(entries.map(\.gameOutcome) == [.accepted, .accepted, .accepted, .accepted])
        #expect(entries.map(\.status) == [.agreement, .agreement, .disagreement, .unknownAssociation])
        let summary = HackResultSummary(result: awarded.result, comparison: entries)
        #expect(summary.slots.map(\.comparison) == [.agreement, .agreement, .disagreement, .unknownAssociation])
        #expect(summary.disagreementLines == ["Glyph 3: the game accepted it, the app's check warned"])
    }

    @Test("Results saved before this rule keep their unread outcomes")
    func savedBefore() throws {
        let saved = #"{"captureSessionID":4,"hackID":7,"state":"partial","isClosed":true,"closeReason":"panelLeft","#
            + #""hackingBonus":{"percent":120,"isFinal":true},"speedBonus":{"percent":55,"isFinal":true},"#
            + #""slots":[{"glyph":"truth","outcome":"accepted","comparison":"unknownAssociation"},"#
            + #"{"glyph":"xm","outcome":"unknown","comparison":"unknownGameOutcome"}]}"#
        let summary = try JSONDecoder().decode(HackResultSummary.self, from: Data(saved.utf8))
        #expect(summary.state == .partial && summary.speedBonus == .init(percent: 55, isFinal: true))
        #expect(summary.slots.map(\.outcome) == [.accepted, .unknown])
        #expect(summary.slots.map(\.comparison) == [.unknownAssociation, .unknownGameOutcome])
        #expect(summary.headline == "Result partly read")
    }
}
