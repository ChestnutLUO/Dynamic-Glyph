import CoreGraphics
import Foundation
import Testing
@testable import GlyphRecognition
@testable import GlyphRecognitionImages

@Suite("Result stage gate", .serialized)
struct ResultStageGateTests {
    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var valueStorage = 0
        func increment() { lock.withLock { valueStorage += 1 } }
        var value: Int { lock.withLock { valueStorage } }
    }

    /// Renders a synthetic 602×1310 portrait result panel with configurable
    /// hexagon colors (`gold`/`magenta`/`unreadable`), bonus labels, and bonus
    /// value digits.
    private func renderResultPanel(hexagons: [ResultSlotAppearance], showLabels: Bool = true,
                                   showValues: Bool = false) throws -> CGImage {
        let w = 602, h = 1310
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let count = hexagons.count
        let centers = ResultScreenReader.slotCenters(count: count).map { $0 * Double(w) }
        let halfWidth = 0.088 * Double(w)
        for (index, state) in hexagons.enumerated() where state != .unreadable {
            if state == .gold {
                ctx.setFillColor(red: 0.95, green: 0.80, blue: 0.15, alpha: 1)
            } else {
                ctx.setFillColor(red: 0.90, green: 0.15, blue: 0.80, alpha: 1)
            }
            for side in [-1.0, 1.0] {
                for step in 0..<16 {
                    let t = Double(step) / 15.0
                    let x = centers[index] + side * halfWidth * (1 - t)
                    let topY = Double(h) * (0.127 + 0.027 * t)
                    let cgY = Double(h) - topY
                    ctx.fill(CGRect(x: x - 4, y: cgY - 4, width: 8, height: 8))
                }
            }
        }

        if showLabels {
            ctx.setFillColor(red: 0.85, green: 0.90, blue: 0.92, alpha: 1)
            ctx.fill(CGRect(x: 0.28 * Double(w), y: Double(h) * (1 - 0.345), width: 0.44 * Double(w), height: 14))
            ctx.fill(CGRect(x: 0.28 * Double(w), y: Double(h) * (1 - 0.505), width: 0.44 * Double(w), height: 14))
        }

        if showValues {
            ctx.setFillColor(red: 0.95, green: 0.95, blue: 0.98, alpha: 1)
            ctx.fill(CGRect(x: 0.38 * Double(w), y: Double(h) * (1 - 0.425), width: 0.24 * Double(w), height: 22))
            ctx.fill(CGRect(x: 0.38 * Double(w), y: Double(h) * (1 - 0.585), width: 0.24 * Double(w), height: 22))
        }
        return try #require(ctx.makeImage())
    }

    @Test("ResultStageGate gates pre-reveal and mid-reveal frames, and stops reading once HackResultTracker confirms final Speed Bonus > 0% via two agreeing reads (Rule 7)")
    func resultStageGateLifecycle() throws {
        let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 42), hackID: 1,
                                        glyphs: ["MORE", "DATA", "GAIN"])
        let memory = GameLanguageMemory(language: .simplifiedChinese, isAutomatic: false)
        let visionCalls = AtomicCounter()
        var tracker = HackResultTracker(context: context)

        let gate = ResultStageGate { image, ctx, time, _, _ in
            visionCalls.increment()
            let apps = try ResultScreenReader().appearances(in: image, count: ctx.glyphs.count)
            let bands = try ResultStageGate.inspectBands(in: image)
            guard bands.hasLabels else {
                return ResultFrameEvidence(context: ctx, sourceTime: time, panelPresent: false)
            }
            let isFinal = apps.last != .unreadable
            return ResultFrameEvidence(context: ctx, sourceTime: time, panelPresent: true,
                                       stageIndex: isFinal ? ctx.glyphs.count - 1 : nil,
                                       hackingBonus: bands.hasBonusValues ? (isFinal ? 120 : 30) : nil,
                                       speedBonus: bands.hasBonusValues ? (isFinal ? 45 : 0) : nil,
                                       appearances: apps,
                                       labelLanguage: .simplifiedChinese)
        }

        let blankPre = try renderResultPanel(hexagons: [.unreadable, .unreadable, .unreadable],
                                             showLabels: true, showValues: false)
        let pipDigitsNoHex = try renderResultPanel(hexagons: [.unreadable, .unreadable, .unreadable],
                                                   showLabels: true, showValues: true)
        let midHex1 = try renderResultPanel(hexagons: [.gold, .unreadable, .unreadable],
                                            showLabels: true, showValues: true)
        let midHex2 = try renderResultPanel(hexagons: [.gold, .gold, .unreadable],
                                            showLabels: true, showValues: true)
        let finalHex = try renderResultPanel(hexagons: [.gold, .gold, .gold],
                                             showLabels: true, showValues: true)
        let panelGone = try renderResultPanel(hexagons: [.unreadable, .unreadable, .unreadable],
                                              showLabels: false, showValues: false)

        let r0 = try gate.read(blankPre, context: context, sourceTime: 10.0, languages: memory)
        tracker.accept(r0); gate.noteTrackerState(tracker.result)
        #expect(r0.panelPresent && r0.labelLanguage == .simplifiedChinese && visionCalls.value == 1)
        #expect(!ResultStageGate.shouldStopReading(tracker.result))

        let r1 = try gate.read(blankPre, context: context, sourceTime: 10.2, languages: memory)
        let r2 = try gate.read(blankPre, context: context, sourceTime: 10.4, languages: memory)
        tracker.accept(r1); tracker.accept(r2); gate.noteTrackerState(tracker.result)
        #expect(r1.panelPresent && r1.labelLanguage == .simplifiedChinese)
        #expect(r2.panelPresent && r2.appearances == [.unreadable, .unreadable, .unreadable])
        #expect(visionCalls.value == 1 && gate.metrics.gatedPreReveal == 2)

        let rPip = try gate.read(pipDigitsNoHex, context: context, sourceTime: 10.6, languages: memory)
        tracker.accept(rPip); gate.noteTrackerState(tracker.result)
        #expect(rPip.panelPresent && rPip.hackingBonus == 30)
        #expect(visionCalls.value == 2)

        let rMid1 = try gate.read(midHex1, context: context, sourceTime: 10.8, languages: memory)
        let rMid2 = try gate.read(midHex2, context: context, sourceTime: 11.0, languages: memory)
        tracker.accept(rMid1); tracker.accept(rMid2); gate.noteTrackerState(tracker.result)
        #expect(rMid1.panelPresent && rMid1.appearances == [.gold, .unreadable, .unreadable])
        #expect(rMid2.panelPresent && rMid2.appearances == [.gold, .gold, .unreadable])
        #expect(visionCalls.value == 2 && gate.metrics.gatedMidReveal == 2)

        let rMidTimeout = try gate.read(midHex2, context: context, sourceTime: 11.85, languages: memory)
        tracker.accept(rMidTimeout); gate.noteTrackerState(tracker.result)
        #expect(rMidTimeout.panelPresent && visionCalls.value == 3)

        let rFin1 = try gate.read(finalHex, context: context, sourceTime: 12.0, languages: memory)
        tracker.accept(rFin1); gate.noteTrackerState(tracker.result)
        #expect(visionCalls.value == 4)
        #expect(!ResultStageGate.shouldStopReading(tracker.result), "One read is not enough to stop")

        let rFin2 = try gate.read(finalHex, context: context, sourceTime: 12.15, languages: memory)
        tracker.accept(rFin2); gate.noteTrackerState(tracker.result)
        #expect(rFin2.hackingBonus == 120 && rFin2.speedBonus == 45)
        #expect(visionCalls.value == 5)
        #expect(tracker.result.state == .complete && tracker.result.finalSpeedBonus == 45)
        #expect(ResultStageGate.shouldStopReading(tracker.result))

        let rDone1 = try gate.read(finalHex, context: context, sourceTime: 12.35, languages: memory)
        let rDone2 = try gate.read(finalHex, context: context, sourceTime: 13.50, languages: memory)
        #expect(rDone1.hackingBonus == 120 && rDone1.sourceTime == 12.35)
        #expect(rDone2.speedBonus == 45 && rDone2.sourceTime == 13.50)
        #expect(visionCalls.value == 5 && gate.metrics.stoppedAfterSpeedBonus == 2)

        let context2 = ResultReadContext(sessionID: CaptureSessionID(rawValue: 42), hackID: 2,
                                         glyphs: ["MORE", "DATA", "GAIN"])
        let rGone = try gate.read(panelGone, context: context2, sourceTime: 20.0, languages: memory)
        #expect(!rGone.panelPresent && visionCalls.value == 6)
    }

    @Test("ResultStageGate.shouldStopReading relies strictly on HackResultTracker Rule 7: stops only for finalSpeedBonus > 0 without contradiction")
    func shouldStopReadingFollowsRule7() {
        let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 9), hackID: 1,
                                        glyphs: ["truth", "idea", "discover", "xm"])
        func frame(_ t: Double, speed: Int?, appearances: [ResultSlotAppearance]) -> ResultFrameEvidence {
            ResultFrameEvidence(context: context, sourceTime: t, panelPresent: true, stageIndex: 3,
                                hackingBonus: 120, speedBonus: speed, appearances: appearances)
        }

        var zeroTracker = HackResultTracker(context: context)
        zeroTracker.accept(frame(0.0, speed: 0, appearances: [.gold, .magenta, .gold, .gold]))
        zeroTracker.accept(frame(0.15, speed: 0, appearances: [.gold, .magenta, .gold, .gold]))
        #expect(zeroTracker.result.state == .complete && zeroTracker.result.finalSpeedBonus == 0)
        #expect(!ResultStageGate.shouldStopReading(zeroTracker.result))

        var settledTracker = HackResultTracker(context: context)
        settledTracker.accept(frame(0.0, speed: 55, appearances: [.unreadable, .unreadable, .unreadable, .gold]))
        #expect(!ResultStageGate.shouldStopReading(settledTracker.result), "Single read must not stop")
        settledTracker.accept(frame(0.15, speed: 55, appearances: [.unreadable, .unreadable, .unreadable, .gold]))
        #expect(settledTracker.result.state == .complete && settledTracker.result.finalSpeedBonus == 55)
        #expect(settledTracker.result.outcomes == [.accepted, .accepted, .accepted, .accepted])
        #expect(ResultStageGate.shouldStopReading(settledTracker.result))

        var conflictTracker = HackResultTracker(context: context)
        conflictTracker.accept(frame(0.0, speed: 55, appearances: [.gold, .magenta, .gold, .gold]))
        conflictTracker.accept(frame(0.15, speed: 55, appearances: [.gold, .magenta, .gold, .gold]))
        #expect(conflictTracker.result.speedBonusContradiction)
        #expect(!ResultStageGate.shouldStopReading(conflictTracker.result))

        var missingHacking = HackResultTracker(context: context)
        missingHacking.accept(ResultFrameEvidence(context: context, sourceTime: 0.0, panelPresent: true, stageIndex: 3,
                                                  hackingBonus: 90, speedBonus: 55,
                                                  appearances: [.gold, .gold, .gold, .gold]))
        missingHacking.accept(ResultFrameEvidence(context: context, sourceTime: 0.15, panelPresent: true, stageIndex: 3,
                                                  hackingBonus: 120, speedBonus: 55,
                                                  appearances: [.gold, .gold, .gold, .gold]))
        #expect(missingHacking.result.finalSpeedBonus == 55)
        #expect(missingHacking.result.finalHackingBonus == nil)
        #expect(missingHacking.result.state == .partial)
        #expect(!ResultStageGate.shouldStopReading(missingHacking.result))
    }

    @Test("When both resultStageGate and resultSettle are enabled, resultStageGate stops speed>0 first while resultSettle still handles speed==0")
    func coexistsCleanlyWithResultSettle() throws {
        let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 11), hackID: 1,
                                        glyphs: ["truth", "idea", "discover", "xm"])
        let region = try #require(ResultSettleLimiter.region(width: 602, height: 1310))
        let stillSig = try #require(StillSignature(columns: ResultSettleLimiter.columns,
                                                   rows: ResultSettleLimiter.rows,
                                                   width: region.width, height: region.height,
                                                   frameWidth: 602, frameHeight: 1310) { _, left, right in
            (right - left) * 40
        })

        var awardedTracker = HackResultTracker(context: context)
        var awardedLimiter = ResultSettleLimiter()
        let e1 = ResultFrameEvidence(context: context, sourceTime: 1.0, panelPresent: true, stageIndex: 3,
                                     hackingBonus: 120, speedBonus: 55, appearances: [.gold, .gold, .gold, .gold])
        let e2 = ResultFrameEvidence(context: context, sourceTime: 1.15, panelPresent: true, stageIndex: 3,
                                     hackingBonus: 120, speedBonus: 55, appearances: [.gold, .gold, .gold, .gold])
        awardedTracker.accept(e1); awardedLimiter.accept(e1, complete: awardedTracker.result.state == .complete, signature: stillSig, region: region)
        awardedTracker.accept(e2); awardedLimiter.accept(e2, complete: awardedTracker.result.state == .complete, signature: stillSig, region: region)
        let stoppedAwarded = ResultStageGate.shouldStopReading(awardedTracker.result)
        #expect(stoppedAwarded)
        let awardedReissue = stoppedAwarded ? nil : awardedLimiter.look(at: 1.30, context: context, panelCandidate: true, signature: stillSig)
        #expect(awardedReissue == nil)

        var zeroTracker = HackResultTracker(context: context)
        var zeroLimiter = ResultSettleLimiter()
        let z1 = ResultFrameEvidence(context: context, sourceTime: 2.0, panelPresent: true, stageIndex: 3,
                                     hackingBonus: 90, speedBonus: 0, appearances: [.gold, .magenta, .gold, .gold])
        let z2 = ResultFrameEvidence(context: context, sourceTime: 2.15, panelPresent: true, stageIndex: 3,
                                     hackingBonus: 90, speedBonus: 0, appearances: [.gold, .magenta, .gold, .gold])
        zeroTracker.accept(z1); zeroLimiter.accept(z1, complete: zeroTracker.result.state == .complete, signature: stillSig, region: region)
        zeroTracker.accept(z2); zeroLimiter.accept(z2, complete: zeroTracker.result.state == .complete, signature: stillSig, region: region)
        let stoppedZero = ResultStageGate.shouldStopReading(zeroTracker.result)
        #expect(!stoppedZero)
        let zeroReissue = stoppedZero ? nil : zeroLimiter.look(at: 2.30, context: context, panelCandidate: true, signature: stillSig)
        #expect(zeroReissue?.sourceTime == 2.30 && zeroReissue?.speedBonus == 0)
    }

    @Test("ResultStageGate.inspectBands detects real labels and bonus values on a captured result fixture")
    func inspectBandsOnRealFixture() throws {
        try ReferenceData.requireScreenshots()
        let url = try ReferenceData.fixturesDirectory.appendingPathComponent("Results/three-final.png")
        let image = try #require(ImageDecoder.cgImage(from: try Data(contentsOf: url)))
        let bands = try ResultStageGate.inspectBands(in: image)
        #expect(bands.hasLabels, "Expected labels detected on Results/three-final.png: \(bands)")
        #expect(bands.hasBonusValues, "Expected bonus values detected on Results/three-final.png: \(bands)")
        #expect(!bands.valueBandsBlank)
    }

    @Test("ResultScreenReader.finalAppearance on FrameTopBand matches full appearances across slot counts and colours")
    func finalAppearanceMatchesFull() throws {
        let reader = ResultScreenReader()
        let cases: [[ResultSlotAppearance]] = [
            [.gold, .gold, .unreadable],
            [.gold, .gold, .gold],
            [.gold, .gold, .magenta],
            [.gold, .gold, .gold, .unreadable],
            [.gold, .gold, .gold, .gold],
            [.gold, .gold, .gold, .gold, .magenta]
        ]
        for hexagons in cases {
            let image = try renderResultPanel(hexagons: hexagons, showLabels: true, showValues: true)
            let full = try reader.appearances(in: image, count: hexagons.count)
            let topBand = try ImageDecoder.topBand(image)
            #expect(ResultScreenReader.finalAppearance(in: topBand, count: hexagons.count) == full.last)
            #expect(ResultScreenReader.finalAppearance(in: image, count: hexagons.count) == full.last)
        }
    }

    @Test("Final-reveal wakeup bypasses a gated mid-reveal frame's cadence lockout at 20 Hz without bypassing after real Vision")
    func finalRevealWakeupBypassesGatedCadence() throws {
        let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 7), hackID: 4,
                                        glyphs: ["LIE", "EQUAL", "FUTURE"])
        let languages = GameLanguageMemory(language: .simplifiedChinese, isAutomatic: false)
        let visionTimes = LockedTimes()
        let gate = ResultStageGate { image, ctx, time, _, _ in
            visionTimes.append(time)
            let appearances = try ResultScreenReader().appearances(in: image, count: ctx.glyphs.count)
            let finalLit = appearances.last != .unreadable
            return ResultFrameEvidence(context: ctx, sourceTime: time, panelPresent: true,
                                       stageIndex: finalLit ? 2 : nil,
                                       hackingBonus: finalLit ? 86 : nil,
                                       speedBonus: finalLit ? 81 : nil,
                                       appearances: appearances, labelLanguage: .simplifiedChinese)
        }

        let blank = try renderResultPanel(hexagons: [.unreadable, .unreadable, .unreadable], showLabels: true, showValues: false)
        let mid2 = try renderResultPanel(hexagons: [.gold, .gold, .unreadable], showLabels: true, showValues: true)
        let final3 = try renderResultPanel(hexagons: [.gold, .gold, .gold], showLabels: true, showValues: true)

        var schedule = GameTextSchedule()
        var tracker = HackResultTracker(context: context)

        func step(_ image: CGImage, at time: Double) throws -> Bool {
            let topBand = try ImageDecoder.topBand(image)
            let wakeup = gate.shouldCheckFinalRevealWakeup(for: context, at: time, minimumInterval: 0.1)
                && ResultScreenReader.finalAppearance(in: topBand, count: context.glyphs.count) != .unreadable
            guard let req = schedule.take(at: time, panelCandidate: true, resultEligible: true,
                                          minimumInterval: wakeup ? 0 : 0.1, readsHeader: false) else {
                return false
            }
            if wakeup { gate.noteFinalRevealWakeup(for: context, at: time) }
            let ev = try gate.read(image, context: context, sourceTime: time, languages: languages)
            schedule.finish(req, panelPresent: ev.panelPresent)
            tracker.accept(ev)
            gate.noteTrackerState(tracker.result)
            return true
        }

        // Initial Vision confirmation at 1.00 s; gated mid-reveal at 1.10 s and 1.20 s.
        #expect(try step(blank, at: 1.00))
        #expect(try !step(mid2, at: 1.05))
        #expect(try step(mid2, at: 1.10))
        #expect(try !step(mid2, at: 1.15), "Still unlit: must not wake up")
        #expect(try step(mid2, at: 1.20), "Gated mid-reveal 50 ms before final reveal")
        #expect(gate.metrics.visionReads == 1 && gate.metrics.gatedMidReveal == 2)

        // Final hexagon lights up at 1.25 s (only 50 ms after gated 1.20 s): must wake up immediately!
        #expect(try step(final3, at: 1.25), "Final hexagon lit: must bypass gated frame's 0.10 s lockout")
        #expect(visionTimes.values == [1.00, 1.25])

        // 50 ms after a REAL Vision read (1.30 s): must stay held by 0.10 s cadence!
        #expect(try !step(final3, at: 1.30), "Must not bypass minimumInterval after a real Vision read")

        // 100 ms after 1.25 s (1.35 s): second final Vision read confirms complete!
        #expect(try step(final3, at: 1.35))
        #expect(visionTimes.values == [1.00, 1.25, 1.35])
        #expect(tracker.result.state == .complete)
        #expect(tracker.result.finalHackingBonus == 86 && tracker.result.finalSpeedBonus == 81)
        #expect(ResultStageGate.shouldStopReading(tracker.result))
    }

    @Test("Result-only wakeup never admits a header or gear read when the schedule rejects the result candidate")
    func finalRevealWakeupNeverAdmitsNonResult() throws {
        let context = ResultReadContext(sessionID: CaptureSessionID(rawValue: 9), hackID: 1,
                                        glyphs: ["LIE", "EQUAL", "FUTURE"])
        let languages = GameLanguageMemory(language: .english, isAutomatic: false)
        let gate = ResultStageGate { image, ctx, time, _, _ in
            let apps = try ResultScreenReader().appearances(in: image, count: ctx.glyphs.count)
            return ResultFrameEvidence(context: ctx, sourceTime: time, panelPresent: true,
                                       appearances: apps, labelLanguage: .english)
        }
        let blank = try renderResultPanel(hexagons: [.unreadable, .unreadable, .unreadable], showLabels: true, showValues: false)
        let mid2 = try renderResultPanel(hexagons: [.gold, .gold, .unreadable], showLabels: true, showValues: true)
        let final3 = try renderResultPanel(hexagons: [.gold, .gold, .gold], showLabels: true, showValues: true)

        // Confirm panel and gate one mid-reveal frame so wakeup would fire at 1.25 s.
        _ = try gate.read(blank, context: context, sourceTime: 1.00, languages: languages)
        _ = try gate.read(mid2, context: context, sourceTime: 1.20, languages: languages)
        #expect(gate.shouldCheckFinalRevealWakeup(for: context, at: 1.25, minimumInterval: 0.1))

        // Simulate a schedule whose result candidate has been rejected after a miss at 1.20 s.
        var schedule = GameTextSchedule()
        let taken = schedule.take(at: 1.20, panelCandidate: true, resultEligible: true,
                                  minimumInterval: 0.1, readsHeader: false)
        let first = try #require(taken)
        schedule.finish(first, panelPresent: false)

        // Result-only wakeup attempt with minimumInterval: 0 must return nil (not header/gear/portal),
        // and fallback with normal minimumInterval: 0.1 must also hold the header at 1.25 s.
        let topBand = try ImageDecoder.topBand(final3)
        #expect(ResultScreenReader.finalAppearance(in: topBand, count: 3) == .gold)
        let wakeupReq = schedule.take(at: 1.25, panelCandidate: true, resultEligible: true,
                                      minimumInterval: 0, gearCandidate: false, headerPriority: false,
                                      portalCandidate: false, commandCandidate: false, countdownCandidate: false,
                                      readsHeader: false, headerInterval: nil, gearInterval: 0.2,
                                      gearPanelPace: nil, admitsHeader: { false })
        #expect(wakeupReq == nil)
        gate.noteResultUnavailable()
        let fallbackReq = schedule.take(at: 1.25, panelCandidate: true, resultEligible: true,
                                        minimumInterval: 0.1, gearCandidate: true, portalCandidate: true,
                                        readsHeader: true)
        #expect(fallbackReq == nil, "Header/gear/portal must not jump minimumInterval at 1.25 s")
        #expect(!gate.shouldCheckFinalRevealWakeup(for: context, at: 1.26, minimumInterval: 0.1),
                "Unavailable result clears wakeup eligibility so subsequent frames do not retry")
    }
}

private final class LockedTimes: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double] = []
    func append(_ value: Double) { lock.withLock { storage.append(value) } }
    var values: [Double] { lock.withLock { storage } }
}
