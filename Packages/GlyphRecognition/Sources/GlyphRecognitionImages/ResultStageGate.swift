import CoreGraphics
import Foundation
import GlyphRecognition

/// Stage-gated result panel reader (`resultStageGate` cut).
///
/// A result panel runs a predictable animation:
/// 1. Panel fades in with both bonus labels (`HACKING BONUS` / `SPEED BONUS`),
///    no hexagons lit, and blank value bands.
/// 2. Each Glyph hexagon lights up one by one (gold or magenta); intermediate
///    stages do not produce final bonus values (`HackResultTracker` discards
///    bonuses until the final stage).
/// 3. The final hexagon lights up and the final bonus percentages settle.
///    Under `HackResultTracker`'s Rule 7 (`settleOutcomes` in Swift and C++),
///    once two agreeing final-stage reads confirm a final Speed Bonus > 0%
///    (and final Hacking Bonus, with no contradiction), every Glyph outcome is
///    settled as `.accepted` and `result.state` becomes `.complete` — at which
///    point result reading for this hack can stop completely
///    (`shouldStopReading(_:)`).
///
/// Once one full Vision read confirms `panelPresent` for the current hack's
/// `ResultReadContext`, this gate avoids redundant accurate Vision OCR during:
/// - **Pre-reveal blank frames**: no hexagon lit and both value bands blank on
///   a dark panel with both labels present (capped at 2.0 s).
/// - **Intermediate reveal frames**: earlier hexagon(s) lit while the final
///   hexagon is still `.unreadable` and both labels are visible (capped at
///   `max(0.6, Double(count - 1) * 0.48)` s so a PiP covering the final hexagon
///   still falls back to Vision). Pure-pixel `appearances(in:)` are still
///   computed on every frame so every slot outcome confirms at the exact frame.
/// - **Post-settlement stop**: callers check `shouldStopReading(_:)` on
///   `HackResultTracker`'s own `HackResult` and stop scheduling further result
///   reads once final Speed Bonus > 0% is confirmed by two agreeing reads.
///   (Direct calls to `read(...)` after `noteTrackerState(_:)` observes
///   `shouldStopReading` also return immediately without Vision.)
///
/// Always falls back to full Vision OCR on the first panel frame, whenever the
/// final hexagon is lit before settlement, whenever bonus value digits appear
/// while hexagons are unreadable (e.g. PiP covering all hexagons), whenever
/// labels disappear, or on any safety timeout.
public final class ResultStageGate: @unchecked Sendable {
    public typealias FullRead = @Sendable (CGImage, ResultReadContext, Double, any GameLanguageRemembering,
                                           @escaping ResultScreenReader.ParserFactory) throws -> ResultFrameEvidence

    /// Pure-pixel summary of the four result-panel text bands across
    /// `x ∈ [0.18, 0.82]` (`y ∈ [0.30, 0.605]`).
    public struct BandPixels: Sendable, Equatable {
        public let hackingLabelBright: Double
        public let hackingLabelDark: Double
        public let speedLabelBright: Double
        public let speedLabelDark: Double
        public let hackingValueBright: Double
        public let hackingValueDark: Double
        public let speedValueBright: Double
        public let speedValueDark: Double

        /// Both bonus labels show bright lettering on the dark panel backdrop.
        public var hasLabels: Bool {
            hackingLabelBright >= 0.005 && speedLabelBright >= 0.005
                && hackingLabelDark >= 0.35 && speedLabelDark >= 0.35
        }

        /// At least one bonus value band holds bright digits/characters.
        public var hasBonusValues: Bool {
            hackingValueBright >= 0.002 || speedValueBright >= 0.002
        }

        /// Both value bands are empty dark panel backdrop (pre-reveal).
        public var valueBandsBlank: Bool {
            !hasBonusValues && hackingValueDark >= 0.40 && speedValueDark >= 0.40
        }
    }

    public struct Metrics: Sendable, Equatable {
        public var visionReads = 0
        public var gatedPreReveal = 0
        public var gatedMidReveal = 0
        public var stoppedAfterSpeedBonus = 0

        public var totalGated: Int { gatedPreReveal + gatedMidReveal + stoppedAfterSpeedBonus }
    }

    /// Maximum seconds to gate blank pre-reveal frames before forcing a Vision check.
    public static let preRevealTimeout = 2.0

    /// Maximum seconds to gate intermediate hexagon reveal frames before
    /// forcing a Vision fallback (handles a PiP covering the final hexagon).
    public static func midRevealTimeout(glyphCount: Int) -> Double {
        max(0.6, Double(max(1, glyphCount - 1)) * 0.48)
    }

    /// True when `HackResultTracker` (Rule 7, `settleOutcomes` in both Swift
    /// and C++ logic) has already confirmed both `finalHackingBonus` and a
    /// `finalSpeedBonus > 0` (each requiring two agreeing final-stage reads
    /// >= 0.1 s apart) with no contradiction, settling all outcomes as accepted
    /// (`state == .complete`).
    ///
    /// Does not duplicate the tracker's confirmation or settlement rules; it
    /// reads the tracker's own `HackResult` directly. When both
    /// `resultStageGate` and `resultSettle` are enabled, this stop check runs
    /// first: a complete hack with `finalSpeedBonus > 0` stops scheduling
    /// result reads completely (no `StillSignature` decode and no reissues),
    /// while a complete hack with `finalSpeedBonus == 0` is not stopped here
    /// and still falls through to `resultSettle` if enabled.
    public static func shouldStopReading(_ result: HackResult?) -> Bool {
        guard let result,
              result.state == .complete,
              result.finalHackingBonus != nil,
              let speed = result.finalSpeedBonus, speed > 0,
              !result.speedBonusContradiction else { return false }
        return true
    }

    private struct State {
        var context: ResultReadContext?
        var confirmedPanel = false
        var confirmedLanguage: GameLanguage?
        var firstPanelTime = 0.0
        var firstMidHexTime: Double?
        var lastSourceTime = -Double.infinity
        var lastResultWasGated = false
        var lastWakeupTime = -Double.infinity
        var stopped = false
        var lastFullRead: ResultFrameEvidence?
    }

    private let lock = NSLock()
    private let fullRead: FullRead
    private var state = State()
    private var metricsStorage = Metrics()

    public init(fullRead: @escaping FullRead = ResultScreenReader.read) {
        self.fullRead = fullRead
    }

    public var metrics: Metrics {
        lock.lock()
        defer { lock.unlock() }
        return metricsStorage
    }

    /// Records a result read skipped at scheduling time because
    /// `shouldStopReading(_:)` was already true.
    public func recordStoppedSkip() {
        lock.lock()
        metricsStorage.stoppedAfterSpeedBonus += 1
        lock.unlock()
    }

    /// Updates stop state directly from `HackResultTracker`'s own `HackResult`.
    public func noteTrackerState(_ result: HackResult?) {
        lock.lock()
        defer { lock.unlock() }
        guard let result, state.context == result.context else { return }
        state.stopped = Self.shouldStopReading(result)
    }

    /// Clears all per-hack gate state (e.g. capture stop, clock break).
    public func reset() {
        lock.lock()
        state = State()
        lock.unlock()
    }

    /// True when the preceding result submission for `context` was a zero-Vision
    /// gated check (pre-reveal or mid-reveal) whose `minimumInterval` lockout
    /// would otherwise block `time`. When the final hexagon just lit up on this
    /// frame, the scheduler can bypass that gated frame's lockout so the first
    /// final-stage Vision read starts immediately on the first lit frame.
    public func shouldCheckFinalRevealWakeup(for context: ResultReadContext, at time: Double,
                                             minimumInterval: Double) -> Bool {
        lock.withLock {
            guard state.context == context,
                  state.confirmedPanel,
                  !state.stopped,
                  state.lastResultWasGated,
                  !context.glyphs.isEmpty,
                  time > state.lastSourceTime,
                  time - state.lastSourceTime < minimumInterval else { return false }
            return time < state.lastWakeupTime || time - state.lastWakeupTime >= minimumInterval
        }
    }

    /// Records that a final-reveal wakeup bypassed a gated frame's cadence at `time`.
    public func noteFinalRevealWakeup(for context: ResultReadContext, at time: Double) {
        lock.withLock {
            guard state.context == context else { return }
            state.lastWakeupTime = time
            state.lastResultWasGated = false
        }
    }

    /// Clears gated wakeup eligibility after a result read failed, went stale,
    /// or was rejected by the schedule so a non-result frame cannot retry.
    public func noteResultUnavailable() {
        lock.withLock {
            state.lastResultWasGated = false
        }
    }

    /// Reads the result panel from `image`, gating redundant Vision OCR passes
    /// during pre-reveal and intermediate hexagon animation, and stopping once
    /// `HackResultTracker` confirms a final Speed Bonus > 0% (`shouldStopReading`).
    public func read(_ image: CGImage, context: ResultReadContext, sourceTime: Double,
                     languages: any GameLanguageRemembering,
                     parsers: @escaping ResultScreenReader.ParserFactory = ResultScreenReader.swiftParsers)
        throws -> ResultFrameEvidence {
        let aspect = Double(image.height) / Double(image.width)
        guard (2.1...2.25).contains(aspect) else {
            return ResultFrameEvidence(context: context, sourceTime: sourceTime, panelPresent: false)
        }

        let snapshot: State = lock.withLock {
            if state.context != context || sourceTime < state.lastSourceTime {
                state = State(context: context)
            }
            return state
        }

        if snapshot.confirmedPanel, !context.glyphs.isEmpty {
            // 1. Already stopped after confirmed final Speed Bonus > 0%
            //    (Rule 7, `HackResultTracker.settleOutcomes`): no further
            //    Vision OCR needed for this hack's result panel.
            if snapshot.stopped, let lastFull = snapshot.lastFullRead {
                lock.withLock {
                    if state.context == context {
                        state.lastSourceTime = sourceTime
                        state.lastResultWasGated = false
                    }
                    metricsStorage.stoppedAfterSpeedBonus += 1
                }
                return lastFull.at(sourceTime: sourceTime)
            }

            let appearances = try ResultScreenReader().appearances(in: image, count: context.glyphs.count)
            let bands = try Self.inspectBands(in: image)
            let finalIndex = context.glyphs.count - 1
            let anyHexLit = appearances.contains { $0 != .unreadable }
            let finalHexLit = appearances.indices.contains(finalIndex) && appearances[finalIndex] != .unreadable

            // 2. Intermediate hexagon reveal: earlier slot(s) lit, final slot
            //    not yet lit. Pure-pixel appearances still advance slot runs;
            //    Vision is unnecessary until the final slot lights up or the
            //    safety timeout expires.
            if anyHexLit && !finalHexLit && context.glyphs.count > 1 {
                let midStart = snapshot.firstMidHexTime ?? sourceTime
                let timeout = Self.midRevealTimeout(glyphCount: context.glyphs.count)
                if sourceTime >= midStart, sourceTime - midStart <= timeout, bands.hasLabels {
                    lock.withLock {
                        if state.context == context {
                            state.firstMidHexTime = state.firstMidHexTime ?? sourceTime
                            state.lastSourceTime = sourceTime
                            state.lastResultWasGated = true
                        }
                        metricsStorage.gatedMidReveal += 1
                    }
                    return ResultFrameEvidence(context: context, sourceTime: sourceTime, panelPresent: true,
                                               appearances: appearances, labelLanguage: snapshot.confirmedLanguage)
                }
            }

            // 3. Blank pre-reveal panel: no hexagons lit yet AND both value
            //    bands are dark and empty (if bonus digits appear while
            //    hexagons are unreadable, e.g. under a PiP, fall through to
            //    Vision immediately).
            if !anyHexLit,
               sourceTime >= snapshot.firstPanelTime,
               sourceTime - snapshot.firstPanelTime <= Self.preRevealTimeout,
               bands.hasLabels, bands.valueBandsBlank {
                lock.withLock {
                    if state.context == context {
                        state.lastSourceTime = sourceTime
                        state.lastResultWasGated = true
                    }
                    metricsStorage.gatedPreReveal += 1
                }
                return ResultFrameEvidence(context: context, sourceTime: sourceTime, panelPresent: true,
                                           appearances: appearances, labelLanguage: snapshot.confirmedLanguage)
            }
        }

        // Full Vision OCR pass.
        let evidence = try fullRead(image, context, sourceTime, languages, parsers)
        lock.withLock {
            metricsStorage.visionReads += 1
            if state.context != context {
                state = State(context: context)
            }
            state.lastSourceTime = sourceTime
            state.lastResultWasGated = false
            if evidence.panelPresent {
                if !state.confirmedPanel {
                    state.confirmedPanel = true
                    state.firstPanelTime = sourceTime
                }
                if let lang = evidence.labelLanguage {
                    state.confirmedLanguage = lang
                }
                state.lastFullRead = evidence
                let finalIndex = context.glyphs.count - 1
                let anyHexLit = evidence.appearances.contains { $0 != .unreadable }
                let finalHexLit = evidence.appearances.indices.contains(finalIndex)
                    && evidence.appearances[finalIndex] != .unreadable
                if anyHexLit && !finalHexLit {
                    state.firstMidHexTime = state.firstMidHexTime ?? sourceTime
                }
            } else {
                state.confirmedPanel = false
                state.confirmedLanguage = nil
                state.firstMidHexTime = nil
                state.stopped = false
                state.lastFullRead = nil
            }
        }
        return evidence
    }

    /// Decodes the central bonus-panel strip (`x ∈ [0.18, 0.82]`,
    /// `y ∈ [0.30, 0.605]`) in a single pass and measures bright and dark pixel
    /// fractions for both label bands and both bonus value bands.
    public static func inspectBands(in image: CGImage) throws -> BandPixels {
        let w = Double(image.width), h = Double(image.height)
        let cropRect = CGRect(x: 0.18 * w, y: 0.30 * h, width: 0.64 * w, height: 0.305 * h).integral
        let decoded = try ImageDecoder.decodeColor(image, in: cropRect)
        let cropMinY = Int(cropRect.minY)
        let cw = decoded.width, ch = decoded.height
        guard cw > 0, ch > 0 else {
            return BandPixels(hackingLabelBright: 0, hackingLabelDark: 0,
                              speedLabelBright: 0, speedLabelDark: 0,
                              hackingValueBright: 0, hackingValueDark: 0,
                              speedValueBright: 0, speedValueDark: 0)
        }

        func rowRange(_ frac: ClosedRange<Double>) -> Range<Int> {
            let lo = max(0, Int((frac.lowerBound * h).rounded()) - cropMinY)
            let hi = min(ch, Int((frac.upperBound * h).rounded()) - cropMinY)
            return lo < hi ? lo..<hi : 0..<0
        }

        func measure(_ rows: Range<Int>) -> (bright: Double, dark: Double) {
            guard !rows.isEmpty else { return (0, 0) }
            let total = rows.count * cw
            var bright = 0, dark = 0
            decoded.pixels.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                let stride = cw * 3
                for y in rows {
                    let row = base + y * stride
                    for x in 0..<cw {
                        let p = row + x * 3
                        let r = Int(p[0]), g = Int(p[1]), b = Int(p[2])
                        let hi = max(r, max(g, b))
                        if hi >= 110 { bright += 1 }
                        let luma = (77 * r + 150 * g + 29 * b) >> 8
                        if luma < 65 { dark += 1 }
                    }
                }
            }
            return (Double(bright) / Double(total), Double(dark) / Double(total))
        }

        let hl = measure(rowRange(0.30...0.37))
        let hv = measure(rowRange(ResultTextParser.hackingValueBand))
        let sl = measure(rowRange(0.46...0.53))
        let sv = measure(rowRange(ResultTextParser.speedValueBand))
        return BandPixels(hackingLabelBright: hl.bright, hackingLabelDark: hl.dark,
                          speedLabelBright: sl.bright, speedLabelDark: sl.dark,
                          hackingValueBright: hv.bright, hackingValueDark: hv.dark,
                          speedValueBright: sv.bright, speedValueDark: sv.dark)
    }
}
