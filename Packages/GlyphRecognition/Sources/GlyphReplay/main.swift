import CoreGraphics
import Foundation
import GlyphRecognition
import GlyphRecognitionImages

/// Replays a directory of captured frames through the whole live pipeline:
/// shape recognition, the slot-indicator reader, header text recognition and
/// the presentation tracker.
///
/// The point is that the boundaries come from the pixels. The expected
/// sequence passed with `--expect` is a manual annotation of what the screen
/// showed, and it is compared against, never fed in.
struct ReplayOptions {
    var glyphs: URL?
    var sequences: URL?
    var interval = 0.05
    var expected: [String] = []
    var expectedSlotCount: Int?
    var frames: [URL] = []
    var quiet = false
    var expectCorrectInput = false
    var timestamps: URL?
    var ablations: Set<Ablation> = []
    var engine = ReplayEngine.swift
    var logic = ReplayLogic.swift
    var cuts: Set<ReplayCut> = []
    var probes: URL?
    var commandMode = "off"
    var gearMode = "off"
    /// Nil reads the game language automatically, starting from English.
    var gameLanguage: GameLanguage? = .english
    /// Recordings keep no unchanged frames, so a still screen looks like a
    /// hole in the timeline; only a longer hole is treated as a break.
    var gearGap = 5.0
    var resultMode = "live"
    var ocrLatency = 0.0
    var expectedBonuses: [Int] = []
    /// As the app with power saving on and the phone constrained (Low Power
    /// Mode, a serious or critical thermal state): frames analysed every
    /// 0.099 s outside a hack, the lane's and gear's spacings doubled with
    /// the panel pace until a panel's rows are confirmed, headers every 1 s
    /// outside a hack and 0.2 s in one, and gear reads without retries.
    var constrained = false
    /// How long a live gear read holds the lane (tool only): `flat` is
    /// `ocrLatency` for every read (the original replay model, the default);
    /// `perPass` is `ocrLatency` x (1 + the read's title passes): its panel
    /// pass plus each title pass, panel-crop or title-zone fallback, so a
    /// constrained read with both title passes costs 3 x `ocrLatency`; row and
    /// quantity rereads are not charged, as in `flat`. `measured` is the sum
    /// of the read's own measured pass times (panel, title, row, quantity) on
    /// this machine, ignoring `ocrLatency`.
    var titlePassCost = "flat"
    /// Title-pass cost sweep (tool only; both nil = unchanged behaviour).
    /// `extraTitleSeconds` X: a live gear read holds the lane `ocrLatency`
    /// exactly as `flat`, plus X for every title pass beyond the read's first
    /// (constrained reads: the title-zone fallback pass; unconstrained reads:
    /// each further family's pass). `titleSeconds` X: `ocrLatency` plus X for
    /// every title pass, the first included. Only with `titlePassCost` flat;
    /// at most one of the two.
    var extraTitleSeconds: Double?
    var titleSeconds: Double?
    /// The gear lane's new-panel rules ("103", the default): a new panel
    /// (`GameTextSchedule.observeGearPanel`) stops the gear read in flight,
    /// which frees the lane `cancelLatency` later (or at its own completion,
    /// if sooner) and delivers nothing; the new panel's first read has no
    /// spacing; constrained analysis is every 0.049 s while a panel shows.
    /// "102" replays the earlier lane without them, for comparison.
    var gearLane = "103"
    var cancelLatency = 0.05
    /// Adds `countdownTrace` to the report: every frame with a banner and
    /// every countdown read, for checking the countdown readings (tool only).
    var countdownTrace = false
}

func parseArguments() throws -> ReplayOptions {
    var options = ReplayOptions()
    var arguments = Array(CommandLine.arguments.dropFirst())
    while let argument = arguments.first {
        arguments.removeFirst()
        switch argument {
        case "--commands":
            guard !arguments.isEmpty else { throw ReplayError.usage("--commands needs off, live, or exhaustive") }
            options.commandMode = arguments.removeFirst()
            guard ["off", "live", "exhaustive"].contains(options.commandMode) else { throw ReplayError.usage("invalid commands mode") }
        case "--game-language":
            guard !arguments.isEmpty else { throw ReplayError.usage("--game-language needs auto or a language code") }
            let value = arguments.removeFirst()
            if value == "auto" { options.gameLanguage = nil }
            else if let language = GameLanguage(rawValue: value) { options.gameLanguage = language }
            else { throw ReplayError.usage("--game-language needs auto, en, zh-Hans, zh-Hant, ja or ko") }
        case "--gear":
            guard !arguments.isEmpty else { throw ReplayError.usage("--gear needs off, live, exhaustive, or only") }
            options.gearMode = arguments.removeFirst()
            guard ["off", "live", "exhaustive", "only"].contains(options.gearMode) else { throw ReplayError.usage("invalid gear mode") }
        case "--gear-gap":
            guard !arguments.isEmpty, let gap = Double(arguments.removeFirst()), gap > 0, gap.isFinite else { throw ReplayError.usage("invalid gear gap") }
            options.gearGap = gap
        case "--frames-manifest":
            guard !arguments.isEmpty else { throw ReplayError.usage("--frames-manifest needs a JSON file") }
            let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: arguments.removeFirst())))
            options.frames += paths.map { URL(fileURLWithPath: $0) }
        case "--results":
            guard !arguments.isEmpty else { throw ReplayError.usage("--results needs off, live, or exhaustive") }
            options.resultMode = arguments.removeFirst()
            guard ["off", "live", "exhaustive"].contains(options.resultMode) else { throw ReplayError.usage("invalid result mode") }
        case "--constrained":
            options.constrained = true
        case "--title-pass-cost":
            guard !arguments.isEmpty else { throw ReplayError.usage("--title-pass-cost needs flat, perPass or measured") }
            options.titlePassCost = arguments.removeFirst()
            guard ["flat", "perPass", "measured"].contains(options.titlePassCost) else {
                throw ReplayError.usage("--title-pass-cost needs flat, perPass or measured")
            }
        case "--extra-title-seconds", "--title-seconds":
            guard !arguments.isEmpty, let seconds = Double(arguments.removeFirst()), seconds >= 0, seconds.isFinite else {
                throw ReplayError.usage("\(argument) needs a number of seconds, 0 or more")
            }
            if argument == "--extra-title-seconds" { options.extraTitleSeconds = seconds } else { options.titleSeconds = seconds }
        case "--gear-lane":
            guard !arguments.isEmpty else { throw ReplayError.usage("--gear-lane needs 103 or 102") }
            options.gearLane = arguments.removeFirst()
            guard ["103", "102"].contains(options.gearLane) else { throw ReplayError.usage("--gear-lane needs 103 or 102") }
        case "--cancel-latency":
            guard !arguments.isEmpty, let latency = Double(arguments.removeFirst()), latency >= 0, latency.isFinite else {
                throw ReplayError.usage("--cancel-latency needs a number of seconds, 0 or more")
            }
            options.cancelLatency = latency
        case "--ocr-latency":
            guard !arguments.isEmpty, let latency = Double(arguments.removeFirst()), latency >= 0, latency.isFinite else { throw ReplayError.usage("invalid OCR latency") }
            options.ocrLatency = latency
        case "--countdown-trace":
            options.countdownTrace = true
        case "--expect-bonuses":
            guard !arguments.isEmpty else { throw ReplayError.usage("--expect-bonuses needs hacking,speed") }
            options.expectedBonuses = arguments.removeFirst().split(separator: ",").compactMap { Int($0) }
            guard options.expectedBonuses.count == 2 else { throw ReplayError.usage("expected two bonuses") }
        case "--glyphs":
            options.glyphs = URL(fileURLWithPath: arguments.removeFirst())
        case "--sequences":
            options.sequences = URL(fileURLWithPath: arguments.removeFirst())
        case "--interval":
            options.interval = Double(arguments.removeFirst()) ?? 0.05
        case "--expect":
            options.expected = arguments.removeFirst().split(separator: ",").map(String.init)
        case "--expect-slots":
            options.expectedSlotCount = Int(arguments.removeFirst())
        case "--expect-correct-input":
            options.expectCorrectInput = true
        case "--quiet":
            options.quiet = true
        case "--timestamps":
            guard !arguments.isEmpty else {
                throw NSError(domain: "GlyphReplay", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "--timestamps requires a JSON file of frame times"])
            }
            options.timestamps = URL(fileURLWithPath: arguments.removeFirst())
        case "--ablate":
            guard !arguments.isEmpty else { throw ReplayError.usage("--ablate requires a list of components") }
            options.ablations = try Ablation.parse(arguments.removeFirst())
        case "--engine":
            guard !arguments.isEmpty else { throw ReplayError.usage("--engine needs swift or cpp") }
            options.engine = try ReplayEngine.parse(arguments.removeFirst())
        case "--logic":
            guard !arguments.isEmpty else { throw ReplayError.usage("--logic needs swift or cpp") }
            options.logic = try ReplayLogic.parse(arguments.removeFirst())
        case "--cut":
            guard !arguments.isEmpty else { throw ReplayError.usage("--cut requires a list of cuts") }
            options.cuts.formUnion(try ReplayCut.parse(arguments.removeFirst()))
        case "--probes":
            guard !arguments.isEmpty else { throw ReplayError.usage("--probes requires a JSON file of times") }
            options.probes = URL(fileURLWithPath: arguments.removeFirst())
        default:
            options.frames.append(URL(fileURLWithPath: argument))
        }
    }
    if options.extraTitleSeconds != nil, options.titleSeconds != nil {
        throw ReplayError.usage("--extra-title-seconds and --title-seconds are exclusive")
    }
    if options.extraTitleSeconds != nil || options.titleSeconds != nil, options.titlePassCost != "flat" {
        throw ReplayError.usage("--extra-title-seconds and --title-seconds need --title-pass-cost flat (the default)")
    }
    try ReplayCut.validate(options.cuts, engine: options.engine)
    if options.cuts.contains(.lazyPortalLevel), options.gearMode != "live" {
        throw ReplayError.usage("--cut lazyPortalLevel needs --gear live: it reads through the lane")
    }
    return options
}

let options: ReplayOptions
do {
    options = try parseArguments()
} catch let error as ReplayError {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(2)
}
guard let glyphsURL = options.glyphs, !options.frames.isEmpty else {
    FileHandle.standardError.write(Data("""
    usage: glyph-replay --glyphs <glyph_line.csv> [--sequences <glyph.csv>]
                        [--interval 0.05] [--expect a,b,c] [--expect-slots n]
                        [--timestamps <seconds.json>] [--probes <seconds.json>]
                        [--results live|exhaustive|off] [--ocr-latency seconds] [--constrained]
                        [--title-pass-cost flat|perPass|measured]
                        [--extra-title-seconds seconds | --title-seconds seconds]
                        [--gear-lane 103|102] [--cancel-latency seconds]
                        [--game-language auto|en|zh-Hans|zh-Hant|ja|ko] [--commands off|live|exhaustive] [--gear off|live|exhaustive|only] [--gear-gap seconds] [--frames-manifest paths.json]
                        [--expect-bonuses hacking,speed]
                        [--ablate a,b,...] [--engine swift|cpp] [--cut a,b,...] [--logic swift|cpp]
                        [--expect-correct-input] [--quiet] <frame.png> ...

    Frames must be in capture order. Every frame goes through the same
    recognition, slot-indicator and header-text code the app runs, less any
    component named in --ablate: \(Ablation.allCases.map(\.rawValue).joined(separator: ", ")).
    --probes records the tracker's state as it stood at each given time.
    --results live shares the bounded header/result OCR lane (default).
    exhaustive reads every candidate; off retains legacy per-frame header OCR.
    --ocr-latency simulates completion delay on the source timeline in live mode.
    --constrained replays the app's power-constrained path (power saving on, Low
    Power Mode or a hot phone): analysis cadence, lane and gear pacing, and
    gear reads without retries. Analysis never rests or goes quiet here.
    --title-pass-cost charges a live gear read's lane time: flat (--ocr-latency,
    the default), perPass (--ocr-latency x (1 + title passes); row and quantity
    rereads uncharged), or measured (the sum of the read's measured OCR pass
    times on this machine).
    --extra-title-seconds X (title-pass cost sweep; flat only): a live gear read
    holds the lane --ocr-latency, exactly as flat, plus X seconds for every
    title pass beyond the read's first, i.e. --ocr-latency + X x max(0, title
    passes - 1). In a constrained read that is the title-zone fallback pass
    (at most one); in an unconstrained read each further family's pass.
    --title-seconds X (flat only): --ocr-latency + X x title passes, the first
    title pass included (the conservative model). Absent: flat, unchanged.
    The two are exclusive; neither works with perPass or measured. Header,
    result and command reads are unaffected. gearSampling reports both
    values (null when absent), titlePasses, extraTitlePasses (passes beyond
    each read's first) and chargedGearSeconds.
    --gear-lane 103 (default) replays the new-panel gear lane: a new panel
    (geometry, GameTextSchedule.observeGearPanel) stops the gear read in
    flight, which delivers nothing and frees the lane --cancel-latency seconds
    later (default 0.05) or at its own completion if sooner; the new panel's
    first read has no spacing; with --constrained, analysis is every 0.049 s
    while the last analysed frame showed a panel. 102 replays the earlier lane.
    gearSampling reports gearLane, cancelLatency, gearCancels and
    gearPanelFrameTimes (analysed frames with panel geometry; times only).
    --engine picks the arm that runs the pixel steps (default swift); --cut
    applies power cuts: \(ReplayCut.allCases.map(\.rawValue).joined(separator: ", ")).
    directPlanes, lazyImage and planeGate have no effect on decoded pictures; directPlanes,
    huntBand and huntHalf need --engine cpp. portalSettle stops reading a
    portal screen once its levels have settled and reports portalHeld, the
    analysed frames it withheld. headerStillSkip has no effect here: the replay
    reads headers through its own lane, which never skips a still header.
    gearSettle answers a gear read due on a settled panel, still against the
    read that settled it, with that read again, and reports gearHeld, the
    reads it answered so. resultSettle answers a result read due on a complete
    result, still against the read that completed it, with that read again,
    and reports resultHeld. gearLeanRead leaves out a gear read's rereads of
    clearly red rows the panel pass read whole and of empty cells, and its
    numeric quantity passes, and reports gearWithheld, the passes left out
    by kind. gearLanguageSettle keeps a gear read of a portal or Bonus panel
    with a name read in an automatic game language a screen has confirmed,
    and reports gearWithheld.languageSweeps, the reads not offered the other
    languages. headerWindowMask, as headerStillSkip, has no effect here: it
    refines the still skip the replay's header lane does not make.
    headerCoverSkip has no effect either: the replay's header lane never
    looks for the app's window over the header. lazyPortalLevel, with --gear
    live, reads no portal screen on view: it keeps pictures of what the
    reader reads and reads them for a hack that starts, when the lane has
    nothing else to do, and reports portalHeld and lazyPortal (pictures
    kept, reads, each hack's claim, and two shadow paces around its start).
    --logic picks the arm that runs the tracker, sessions, schedules and
    parsers (default swift).

    """.utf8))
    exit(2)
}

/// Availability is checked once, around the whole run: text recognition needs
/// macOS 15, while the recognition core itself still supports older systems and
/// the package's declared minimum is left alone.
@available(macOS 15.0, iOS 18.0, *)
func replay(_ options: ReplayOptions, glyphsURL: URL) async throws {
    let table = try GlyphTable.parse(csv: String(contentsOf: glyphsURL, encoding: .utf8))
    let sequenceTable = try options.sequences.map {
        try SequenceTable.parse(csv: String(contentsOf: $0, encoding: .utf8))
    }
    let layout = GameUILayout()
    let sessionID = CaptureSessionID(rawValue: 1)
    // Every logic object comes from one arm: the tracker, the sessions, the
    // schedules, the language memory and the parsers.
    let logic = makeReplayLogicSet(options.logic, table: table, sequenceTable: sequenceTable, sessionID: sessionID,
                                   language: options.gameLanguage)
    let predictor = logic.predictor
    let languages = logic.languageMemory
    let usesHeaderVisualCache = options.cuts.contains(.headerVisualCache)
    let headerTemplateCache = usesHeaderVisualCache ? HeaderTemplateCache() : nil
    // The header follows the language found on other screens.
    var headerRecognizer: HeaderTextRecognizer {
        let language = languages.current
        return HeaderTextRecognizer(layout: layout, language: language, matcher: logic.headerPhraseMatcher(language),
                                    templateCache: headerTemplateCache, skipsAbsentHeaders: usesHeaderVisualCache)
    }
    let sourceTimes = try options.timestamps.map {
        try JSONDecoder().decode([Double].self, from: Data(contentsOf: $0))
    }
    if let sourceTimes {
        guard sourceTimes.count == options.frames.count,
              sourceTimes.allSatisfy({ $0.isFinite }),
              zip(sourceTimes, sourceTimes.dropFirst()).allSatisfy({ $0 < $1 }) else {
            throw NSError(domain: "GlyphReplay", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "timestamps must be finite, increasing, and match the frame count"])
        }
    }

    let probeTimes = try options.probes.map {
        try JSONDecoder().decode([Double].self, from: Data(contentsOf: $0)).sorted()
    } ?? []
    guard probeTimes.allSatisfy(\.isFinite) else {
        throw ReplayError.usage("probe times must be finite")
    }
    let ablations = options.ablations
    let shapeAblator = ShapeAblator(ablations: ablations)
    let freshFitRecognizer = GlyphFrameRecognizer(table: table)

    // The pixel steps: luminance, result panel, node array and Glyph read,
    // slot strip and timer, gear and portal panels.
    let engine = try makeReplayEngine(options.engine, cuts: options.cuts, table: table, layout: layout)
    var tracker = logic.makeTracker(Ablation.policy(for: ablations))
    guard var validator = logic.inputValidator else {
        preconditionFailure("a logic set made with a Glyph table has an input validator")
    }
    var resultSession = logic.resultSession
    let commands = logic.commandNoticeCapture
    // `commandNoticeCache` applies only on the Swift logic arm; under C++
    // logic `commands` is `CxxCommandNoticeCapture` and ignores the cut.
    if options.logic == .swift, let capture = commands as? CommandNoticeCapture {
        capture.usesSignatureCache = options.cuts.contains(.commandNoticeCache)
    }
    var commandScreen = logic.commandScreen
    var pendingCommand: (CommandNoticeFrame, CommandNoticeReading)?
    var commandReadings: [[String: Any]] = []
    func acceptCommand(_ frame: CommandNoticeFrame, _ read: CommandNoticeReading) {
        commands.accept(read, frame: frame)
        commandReadings.append(["sourceTime": frame.sourceTime, "noticeID": frame.id,
                                "notice": read.notice?.rawValue ?? "unreadable",
                                "confidence": read.confidence, "language": read.language ?? "unknown"])
    }
    var textSchedule = logic.textSchedule
    let gearTitleMemory = logic.makeGearTitleMemory()
    var gearTracker = logic.gearTracker
    var gearSession = logic.gearSession
    let gearLogic = logic.gearReaderLogic
    let commandLogic = logic.commandReaderLogic
    var gearReadings: [GearDropFrameEvidence] = []
    var gearGroups: [GearDropSummary] = []
    func acceptGear(_ evidence: GearDropFrameEvidence) {
        gearReadings.append(evidence)
        if let closed = gearTracker.accept(evidence) { gearGroups.append(gearSession.close(closed)) }
    }
    // What the pending gear read says beyond its evidence, and each read's
    // OCR passes (counts and confidences only), as the app's session log has.
    var pendingUntitledPanel = false
    // `gearSettle`: the pending gear read is a settled reading issued again.
    var pendingGearReissued = false
    // `resultSettle`: the pending result read is a reading issued again.
    var pendingResultReissued = false
    var gearReadPasses: [[String: Any]] = []
    // The pending gear read's lane time (`titlePassCost`).
    var pendingGearLatency = options.ocrLatency
    // The new-panel lane ("103"): the frame time a new panel stopped the
    // pending gear read at, and every such stop (times only).
    let lane103 = options.gearLane == "103"
    var pendingCancelledAt: Double?
    var gearCancels: [[String: Any]] = []
    var lastAnalysedShowedGear = false
    // Source times of analysed frames that showed panel geometry: frame work
    // per hack, for either lane (times only).
    var gearPanelFrameTimes: [Double] = []
    var titlePassCount = 0, chargedGearSeconds = 0.0, extraTitlePassCount = 0
    let leanGearRead = options.cuts.contains(.gearLeanRead)
    let settlesGearLanguage = options.cuts.contains(.gearLanguageSettle)
    /// What `gearLeanRead` and `gearLanguageSettle` left out of every gear
    /// read, by kind.
    var gearWithheld = (redRows: 0, emptyCells: 0, quantities: 0, languageSweeps: 0)
    func noteWithheld(_ withheld: GearReadWithheld) {
        gearWithheld.redRows += withheld.redRows
        gearWithheld.emptyCells += withheld.emptyCells
        gearWithheld.quantities += withheld.quantities
        gearWithheld.languageSweeps += withheld.languageSweeps
    }
    func readGear(_ image: CGImage, bounds: GearDropPanelBounds, at time: Double) throws -> GearDropFrameEvidence {
        let reading = try GearDropScreenReader.reading(image, bounds: bounds, sourceTime: time, titleMemory: gearTitleMemory,
                                                       languages: languages, retries: !options.constrained,
                                                       rereadsUnreadableRows: true, lean: leanGearRead,
                                                       settlesLanguage: settlesGearLanguage, logic: gearLogic)
        noteWithheld(reading.withheld)
        pendingUntitledPanel = reading.untitledPanel
        let titlePasses = reading.passes.filter { $0.purpose == .title }.count
        titlePassCount += titlePasses
        switch options.titlePassCost {
        case "perPass": pendingGearLatency = options.ocrLatency * Double(1 + titlePasses)
        case "measured": pendingGearLatency = reading.passes.reduce(0) { $0 + $1.milliseconds } / 1000
        default:
            pendingGearLatency = options.ocrLatency
            if let extra = options.extraTitleSeconds {
                pendingGearLatency += extra * Double(max(0, titlePasses - 1))
            } else if let each = options.titleSeconds {
                pendingGearLatency += each * Double(titlePasses)
            }
        }
        extraTitlePassCount += max(0, titlePasses - 1)
        chargedGearSeconds += pendingGearLatency
        gearReadPasses.append(["sourceTime": time, "untitledPanel": reading.untitledPanel,
                               "chargedSeconds": pendingGearLatency,
                               "passes": reading.passes.map(\.logRow)])
        return reading.evidence
    }
    // The app's constrained spacings (GameHeaderReader): doubled, except the
    // panel pace while a found panel's rows are still unconfirmed.
    let laneInterval = options.constrained ? 0.2 : 0.1, gearInterval = options.constrained ? 0.4 : 0.2
    func gearPanelPace() -> GameTextSchedule.Pace? {
        options.constrained && !gearTracker.currentPanelSettled
            ? .init(minimumInterval: 0.1, gearInterval: 0.2) : nil
    }
    let gearSettle = options.cuts.contains(.gearSettle)
    var gearLimiter = GearSettleLimiter()
    /// Gear reads `gearSettle` answered with a settled reading.
    var gearHeld = 0
    /// The frame a real gear read was taken from, with its signature.
    var gearSettleFrame: (time: Double, signature: StillSignature?, region: PanelRegion,
                          bounds: GearDropPanelBounds)?
    /// The grid over the panel's region of the decoded picture, as the app
    /// builds it from the capture's planes.
    func gearSignature(_ image: CGImage, over region: PanelRegion) -> StillSignature? {
        let rect = CGRect(x: region.left, y: region.top, width: region.width, height: region.height)
        guard let crop = try? ImageDecoder.decodeColor(image, in: rect) else { return nil }
        return StillSignature(rgb: crop.pixels, width: crop.width, rows: 0..<crop.height, frameWidth: image.width,
                              frameHeight: image.height, columns: GearSettleLimiter.columns,
                              gridRows: GearSettleLimiter.rows)
    }
    /// An analysed frame's look, as `LiveGlyphOutput`'s: the settled reading
    /// at `time`, or nil to read.
    func gearSettleLook(_ image: CGImage, bounds: GearDropPanelBounds?, at time: Double) -> GearDropFrameEvidence? {
        guard gearSettle else { return nil }
        guard bounds != nil else { gearLimiter.reset(); return nil }
        guard gearLimiter.isSettled else { return nil }
        let signature = gearLimiter.region.flatMap { gearSignature(image, over: $0) }
        return gearLimiter.look(at: time, settled: gearTracker.currentPanelSettled, signature: signature,
                                bounds: bounds)
    }
    /// A real gear read starts on this frame.
    func noteGearFrame(_ image: CGImage, bounds: GearDropPanelBounds, at time: Double) {
        guard gearSettle, let region = GearSettleLimiter.region(bounds, width: image.width,
                                                                height: image.height) else { return }
        gearSettleFrame = (time, gearSignature(image, over: region), region, bounds)
    }
    /// A real gear read was accepted or rejected by the tracker.
    func noteGearRead(_ evidence: GearDropFrameEvidence, accepted: Bool) {
        guard gearSettle else { return }
        defer { gearSettleFrame = nil }
        guard accepted, let frame = gearSettleFrame, frame.time == evidence.sourceTime else {
            gearLimiter.reset(); return
        }
        gearLimiter.accept(evidence, settled: gearTracker.currentPanelSettled, signature: frame.signature,
                           region: frame.region, bounds: frame.bounds)
    }
    /// Takes the frame's gear read: the settled reading when `settled` is
    /// given, which costs the lane nothing, else a real read.
    func takeGear(_ request: GameTextSchedule.Request, _ image: CGImage, bounds: GearDropPanelBounds,
                  settled: GearDropFrameEvidence?, at time: Double) throws {
        if let settled {
            gearHeld += 1
            pendingGearLatency = 0; pendingUntitledPanel = false; pendingGearReissued = true
            pending = (request, nil, nil, settled, nil)
        } else {
            noteGearFrame(image, bounds: bounds, at: time)
            pending = (request, nil, nil, try readGear(image, bounds: bounds, at: time), nil)
        }
    }
    let resultSettle = options.cuts.contains(.resultSettle)
    let resultStageGateEnabled = options.cuts.contains(.resultStageGate)
    let resultStageGate = ResultStageGate()
    var resultLimiter = ResultSettleLimiter()
    /// Result reads `resultSettle` answered with a complete result's reading.
    var resultHeld = 0
    var resultSettleFrame: (time: Double, signature: StillSignature?, region: PanelRegion)?
    func resultSignature(_ image: CGImage, over region: PanelRegion) -> StillSignature? {
        let rect = CGRect(x: region.left, y: region.top, width: region.width, height: region.height)
        guard let crop = try? ImageDecoder.decodeColor(image, in: rect) else { return nil }
        return StillSignature(rgb: crop.pixels, width: crop.width, rows: 0..<crop.height, frameWidth: image.width,
                              frameHeight: image.height, columns: ResultSettleLimiter.columns,
                              gridRows: ResultSettleLimiter.rows)
    }
    /// An analysed frame's look, as `LiveGlyphOutput`'s.
    func resultSettleLook(_ image: CGImage, panelCandidate: Bool, at time: Double) -> ResultFrameEvidence? {
        guard resultSettle else { return nil }
        let signature = resultLimiter.isSettled ? resultLimiter.region.flatMap { resultSignature(image, over: $0) } : nil
        return resultLimiter.look(at: time, context: resultSession.context, panelCandidate: panelCandidate,
                                  signature: signature)
    }
    func noteResultFrame(_ image: CGImage, at time: Double) {
        guard resultSettle, let region = ResultSettleLimiter.region(width: image.width, height: image.height) else {
            return
        }
        resultSettleFrame = (time, resultSignature(image, over: region), region)
    }
    func noteResultRead(_ evidence: ResultFrameEvidence) {
        guard resultSettle else { return }
        defer { resultSettleFrame = nil }
        guard let frame = resultSettleFrame, frame.time == evidence.sourceTime else { resultLimiter.reset(); return }
        resultLimiter.accept(evidence, complete: resultSession.tracker?.result.state == .complete,
                             signature: frame.signature, region: frame.region)
    }
    func encoded<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    }
    var cachedHeader: HeaderReading?
    var pending: (GameTextSchedule.Request, HeaderReading?, ResultFrameEvidence?, GearDropFrameEvidence?,
                  PortalScreenEvidence?)?
    // The portal screen before each hack, for its level; read with gear.
    let portalReader = PortalScreenReader(parser: logic.portalScreenParser)
    var portalObserver = logic.portalObserver
    let portalSettle = options.cuts.contains(.portalSettle)
    var portalLimiter = PortalReadLimiter()
    /// Analysed frames whose portal read `portalSettle` withheld.
    var portalHeld = 0
    var portalScreens: [Int: PortalScreenEvidence] = [:]
    var glyphCounts: [Int: Int] = [:]
    var portalReadings: [PortalScreenEvidence] = []
    // `lazyPortalLevel`: no portal screen is read on view. Pictures of what
    // the reader reads are kept and read for a hack that starts, when the
    // lane has nothing else to do, as `LiveGlyphOutput` does.
    let lazyPortal = options.cuts.contains(.lazyPortalLevel)
    var portalKeeper = PortalPictureKeeper<PortalScreenPicture>()
    /// The lane's portal read in flight is this kept picture's.
    var pendingKeptRead: PortalPictureKeeper<PortalScreenPicture>.Read?
    var resultReadings: [[String: Any]] = []
    var resultSummaries: [[String: Any]] = []
    var ocrCounts: [String: Int] = [:]
    // Countdowns the game states, read as the app reads them: the cooldown
    // banner on any frame outside a presentation or input, the drone timer
    // whenever the drone view shows (`DroneViewWatch`).
    var countdownTracker = logic.countdownTracker
    var bannerWatch = CooldownBannerWatch()
    var droneViewWatch = DroneViewWatch()
    var countdownReadings: [[String: Any]] = []
    var countdownsStarted: [[String: Any]] = []
    /// A read the lane took: its outcome, and for a drone read that checked
    /// the footer, the verdict.
    var pendingCountdown: (kind: CountdownKind, outcome: CountdownTextReader.Outcome, footer: Bool?)?
    var countdownTrace: [[String: Any]] = []
    /// The countdown read this frame asks the lane for: what, where, and
    /// for a drone read, whether it checks the footer too.
    struct CountdownAsk {
        let kind: CountdownKind
        let rect: CGRect
        var checksFooter = false
    }
    func countdownRequest(_ image: CGImage, at time: Double) throws -> CountdownAsk? {
        guard tracker.state != .presenting, tracker.state != .input else { return nil }
        let look = droneViewWatch.look(at: time, labelShown: {
            ocrCounts["droneLabelLook", default: 0] += 1
            let gate = DroneLook.planesMayHoldLabel(image)
            ocrCounts["droneGateNanoseconds", default: 0] += Int(clamping: gate.nanoseconds)
            guard gate.passes else {
                ocrCounts["droneGated", default: 0] += 1
                return false
            }
            let shown = (try? DroneFooterProbe.textPixels(in: image)).map(DroneFooterProbe.showsLabel) == true
            if shown { ocrCounts["droneLabelShown", default: 0] += 1 }
            return shown
        }, cells: {
            let rect = DroneTimerProbe.textRect(width: image.width, height: image.height)
            let cells = (try? ImageDecoder.decodeColor(image, in: rect)).map(DroneTimerProbe.pinkCells)
            if options.countdownTrace {
                countdownTrace.append(["time": time, "droneLabel": true, "pinkCells": cells.map(\.nonzeroBitCount) ?? -1])
            }
            return cells
        })
        if look.wantsPace { ocrCounts["droneWantsPace", default: 0] += 1 }
        if look.reads {
            return CountdownAsk(kind: .drone, rect: DroneTimerProbe.textRect(width: image.width, height: image.height),
                                checksFooter: look.checksFooter)
        }
        let banner = try CooldownBannerDetector.detect(image: image)
        if options.countdownTrace, let banner {
            countdownTrace.append(["time": time, "banner": [banner.topLine, banner.bottomLine]])
        }
        guard bannerWatch.wantsRead(present: banner != nil, at: time), let banner else { return nil }
        return CountdownAsk(kind: .portal, rect: banner.textRect(width: image.width))
    }
    /// Reads the countdown the lane admitted, to be delivered with the lane's read.
    func takeCountdown(_ countdown: CountdownAsk, _ image: CGImage, at time: Double) throws {
        ocrCounts["countdown", default: 0] += 1
        if countdown.kind == .drone {
            droneViewWatch.didSubmit(at: time, checksFooter: countdown.checksFooter)
        } else {
            bannerWatch.didSubmit(at: time)
        }
        var footer: Bool?
        if countdown.checksFooter {
            ocrCounts["droneFooterCheck", default: 0] += 1
            let isDrone = try DroneFooterProbe.readCrop(image).map {
                try CommandNoticeReader.readsDroneFooter($0, sourceTime: time, languages: languages,
                                                         logic: commandLogic)
            } ?? false
            footer = isDrone
            if !isDrone {
                pendingCountdown = (countdown.kind, .nothing, false)
                if options.countdownTrace { countdownTrace.append(["time": time, "read": "droneFooter", "drone": false]) }
                return
            }
        }
        guard let crop = image.cropping(to: countdown.rect) else {
            pendingCountdown = (countdown.kind, .nothing, footer)
            return
        }
        if countdown.kind == .drone { ocrCounts["droneTimerRead", default: 0] += 1 }
        let language = languages.current
        let read = try CountdownTextReader.reading(crop, kind: countdown.kind, language: language,
                                                   text: logic.textMatcher(language))
        pendingCountdown = (countdown.kind, read.outcome, footer)
        if options.countdownTrace {
            let described = { (lines: [CountdownTextReader.Line]) in
                lines.map { "\($0.text) \(String(format: "%.2f", $0.confidence))" }
            }
            var entry: [String: Any] = ["time": time, "read": countdown.kind.rawValue, "outcome": "\(read.outcome)",
                                        "lines": described(read.lines)]
            if let footer { entry["footer"] = footer }
            if let lettering = read.letteringLines { entry["letteringLines"] = described(lettering) }
            countdownTrace.append(entry)
        }
    }
    func acceptCountdown(_ countdown: (kind: CountdownKind, outcome: CountdownTextReader.Outcome, footer: Bool?),
                         sourceTime: Double) {
        if countdown.kind == .drone, countdown.footer == false {
            droneViewWatch.didRead(.noValue, footer: false, sourceTime: sourceTime)
            return
        }
        /// A read with a value: to the tracker, and its reading to the report.
        func accept(_ read: CountdownRead) {
            let accepted = countdownTracker.accept(read)
            if countdown.kind == .portal { bannerWatch.didRead(seconds: read.seconds, confirms: accepted != nil) }
            if countdown.kind == .drone {
                let settles = accepted != nil || countdownTracker.runsDrone(endingWith: read)
                droneViewWatch.didRead(.countdown(settles: settles), footer: countdown.footer, sourceTime: sourceTime)
            }
            guard let reading = accepted else { return }
            var row: [String: Any] = ["kind": reading.kind.rawValue, "seconds": reading.seconds,
                                      "sourceTime": reading.sourceTime, "endTime": reading.endTime,
                                      "confirmedAt": sourceTime]
            if reading.isUnusual { row["unusual"] = true }
            countdownReadings.append(row)
            for countdown in countdownTracker.countdowns where !countdownsStarted.contains(where: {
                $0["endTime"] as? Double == countdown.endTime && $0["kind"] as? String == countdown.kind.rawValue
            }) {
                countdownsStarted.append(["kind": countdown.kind.rawValue, "endTime": countdown.endTime,
                                          "sourceTime": countdown.sourceTime])
            }
        }
        switch countdown.outcome {
        case .seconds(let seconds, _):
            accept(CountdownRead(kind: countdown.kind, seconds: seconds, sourceTime: sourceTime))
        case .burnout(let seconds, _):
            accept(CountdownRead(kind: .burnout, seconds: seconds, sourceTime: sourceTime))
        case .otherText:
            if countdown.kind == .portal { bannerWatch.didReadOtherText() }
        case .nothing:
            if countdown.kind == .portal { bannerWatch.didRead(seconds: nil, confirms: false) }
        case .textWithDigits(let text):
            if countdown.kind == .portal { bannerWatch.didReadTextWithDigits(text) }
        case .ready:
            break
        }
        if countdown.kind == .drone {
            switch countdown.outcome {
            case .seconds: break
            case .ready: droneViewWatch.didRead(.ready, footer: countdown.footer, sourceTime: sourceTime)
            case .otherText, .nothing, .textWithDigits, .burnout:
                droneViewWatch.didRead(.noValue, footer: countdown.footer, sourceTime: sourceTime)
            }
        }
    }
    func summary(_ result: HackResult, comparison: (any ValidatorResultComparing)?) -> [String: Any] {
        var row = result.diagnosticRow
        row["commands"] = result.context.commands.flatMap { try? encoded($0) }
        row["comparisons"] = comparison?.compare(result).map(\.diagnosticRow) ?? []
        row["supersededAttemptIDs"] = comparison?.supersededAttemptIDs.sorted() ?? []
        return row
    }
    func consumePending(at time: Double) {
        guard let ready = pending else { return }
        var done = ready.0.sourceTime + (ready.0.mode == .gear ? pendingGearLatency
            : pendingResultReissued ? 0 : options.ocrLatency)
        if let cancelledAt = pendingCancelledAt { done = min(done, cancelledAt + options.cancelLatency) }
        guard time + 1e-9 >= done else { return }
        if let cancelledAt = pendingCancelledAt {
            // Stopped for a new panel: no evidence, no miss; the lane is free.
            pendingCancelledAt = nil
            gearCancels.append(["sourceTime": ready.0.sourceTime, "requestedAt": cancelledAt, "freedAt": done])
            textSchedule.finish(ready.0)
            pendingUntitledPanel = false; pendingGearReissued = false
            if gearSettle { gearLimiter.reset(); gearSettleFrame = nil }
            pending = nil
            return
        }
        textSchedule.finish(ready.0, panelPresent: ready.2?.panelPresent == true || ready.3?.stage == .portal || ready.3?.stage == .bonus,
                            untitledPanel: ready.0.mode == .gear && pendingUntitledPanel)
        pendingUntitledPanel = false
        if let value = ready.1 { cachedHeader = value }
        if let value = ready.2 {
            resultSession.accept(value)
            if resultStageGateEnabled {
                resultStageGate.noteTrackerState(resultSession.tracker?.result)
            }
            resultReadings.append(value.diagnosticRow)
            if !pendingResultReissued { noteResultRead(value) }
        }
        pendingResultReissued = false
        if let value = ready.3 {
            acceptGear(value)
            if !pendingGearReissued {
                noteGearRead(value, accepted: gearTracker.readingDisposition == .accepted)
            }
        }
        pendingGearReissued = false
        if ready.0.mode == .portal, let kept = pendingKeptRead {
            // A kept picture's read, for its claim: nil when it failed.
            pendingKeptRead = nil
            portalKeeper.finished(kept, evidence: ready.4)
        } else if let value = ready.4 {
            portalObserver.accept(value); portalReadings.append(value)
            if portalSettle { portalLimiter.accept(value) }
        }
        if let (frame, read) = pendingCommand { acceptCommand(frame, read); pendingCommand = nil }
        if let countdown = pendingCountdown { acceptCountdown(countdown, sourceTime: ready.0.sourceTime); pendingCountdown = nil }
        pending = nil
    }
    var inputEvents: [[String: Any]] = []
    var inputResults: [InputCheckResult] = []
    var probes: [[String: Any]] = []
    var lastTimerVisible = false
    func probe(at probeTime: Double, frameTime: Double?) -> [String: Any] {
        func outlook(_ observed: [GlyphID], _ length: Int?) -> [String: Any] {
            let result = predictor?.outlook(observed: observed, expectedLength: length) ?? .unavailable
            return ["state": result.state.rawValue, "candidates": result.candidateCount,
                    "predictedSuffix": result.predictedSuffix.map(\.name)]
        }
        let prefix = tracker.confirmedPrefix
        let time = frameTime ?? 0
        let snapshot = GlyphDisplaySnapshot(captureSessionID: sessionID, hackID: tracker.hackID,
            revision: tracker.revision, liveness: .live, state: tracker.state,
            phaseSource: tracker.phaseSource, acceptance: .trackingSequence,
            sourceFrameTime: time, evidenceArrivalUptime: time,
            expectedSlotCount: tracker.expectedSlotCount, slots: tracker.slots,
            currentSlotIndex: tracker.currentSlotIndex, inputSlotIndex: tracker.inputSlotIndex,
            inputSlotObservedTime: tracker.lastIndicatorTime,
            indicatorsObstructed: tracker.indicatorsObstructed,
            slotCountConflict: tracker.slotCountConflict, isFrozen: tracker.isFrozen,
            provisionalGlyph: nil, provisionalExtensionCount: 0,
            outlook: predictor?.outlook(observed: prefix, expectedLength: tracker.expectedSlotCount) ?? .unavailable,
            calibrationSummary: "replay")
        let guidance = snapshot.upcomingGuidance()
        return [
            "probeTime": probeTime,
            "frameTime": frameTime ?? NSNull(),
            "hackID": tracker.hackID,
            "trackingState": tracker.state.rawValue,
            "phaseSource": tracker.phaseSource.rawValue,
            "inputTimerVisible": lastTimerVisible,
            "inputSlotIndex": tracker.inputSlotIndex ?? NSNull(),
            "guidanceFirstSlotIndex": guidance?.firstSlotIndex ?? NSNull(),
            "guidanceGlyphs": guidance?.styles.map { $0.glyph?.name ?? "?" } ?? [],
            "expectedSlotCount": tracker.expectedSlotCount ?? NSNull(),
            "slots": tracker.slots.map { slot -> [String: Any] in
                ["index": slot.index, "status": slot.status.rawValue, "glyph": slot.glyph?.name ?? NSNull(),
                 "alternatives": slot.alternatives.map(\.name)]
            },
            "confirmedPrefix": prefix.map(\.name),
            // How early the table would have answered, one confirmed Glyph at a time.
            "prefixOutlooks": prefix.indices.map { end -> [String: Any] in
                let observed = Array(prefix[...end])
                return ["observed": observed.count,
                        "withSlotCount": outlook(observed, tracker.expectedSlotCount),
                        "withoutSlotCount": outlook(observed, nil)]
            }
        ]
    }
    var lastFrameTime: Double?
    var events: [TrackingEvent] = []
    var headerCounts: [String: Int] = [:]
    var slotRejections: [String: Int] = [:]
    /// Frames with our own window over one side of the strip; those with an
    /// indicator row beside it; those with the countdown beside it.
    var windowCover = (frames: 0, rows: 0, timers: 0)
    var phaseSources: [String: Int] = [:]
    var obstructedFrames = 0
    // As the app without Glyph assistance: panels only, no Glyph hack followed.
    let gearOnly = options.gearMode == "only"
    // Constrained analysis cadence, as LiveGlyphOutput: a 20-Hz look, then the
    // pace's interval, the full one only inside a hack.
    var lastLooked = -Double.infinity, lastSample = -Double.infinity
    /// The new-panel lane's check, on every analysed frame before `take`.
    func observeGearPanel(_ bounds: GearDropPanelBounds?, at time: Double) {
        guard lane103, let request = textSchedule.observeGearPanel(bounds, at: time,
                  previousPanelUnconfirmed: gearTracker.isObserving && !gearTracker.currentPanelSettled),
              pending?.0 == request else { return }
        pendingCancelledAt = time
    }
    func inHack(at time: Double) -> Bool {
        let phaseAge = time - (tracker.lastPhaseTime ?? -.infinity)
        return tracker.state == .presenting || tracker.state == .input || tracker.state == .command
            || commandScreen.watching
            || tracker.state == .interrupted && phaseAge.isFinite && phaseAge >= 0 && phaseAge < 5
    }
    var analysedFrames = 0

    // `lazyPortalLevel`'s claims and what it measures: times and counts only.
    /// Each claim being read: its hack's start, and when the hack's gear was
    /// delivered (its group closed or its wait ended), which goes without the
    /// level; the level then follows.
    var keptClaims: [Int: (startedAt: Double, deliveredAt: Double?)] = [:]
    /// `levelsAfterGear`: hacks whose level followed their gear.
    var lazyCounts = (kept: 0, reads: 0, failed: 0, abandoned: 0, levelsAfterGear: 0, keptBytes: 0)
    /// Looks on which a due read waited, by what held it back.
    var lazyBlocked: [String: Int] = [:]
    var lazyHacks: [Int: [String: Any]] = [:]
    /// Per portal look: the largest cell change from the last look.
    var lazyLooks: [[String: Any]] = []
    var lastPortalSignature: [StillSignature]?
    var lastPortalLookAt: Double?, firstSignAfterPortal: Double?
    /// Analysed looks without a portal screen since the last portal look,
    /// for the visit rule: how many, how many bright, how many with a sign.
    var othersSincePortal = (looks: 0, bright: 0, signs: 0)
    var scannedGearGroups = 0, scannedGearEvents = 0
    /// Two shadows of the app's pace over these frames: with the portal
    /// screen as activity (the app without the cut) and without (with it).
    var shadowPaces = [AnalysisRateController(), AnalysisRateController()]
    var shadowLastSample = [-Double.infinity, -Double.infinity]
    var shadowBusy = [false, false]
    var shadowAnalysed = [0, 0]
    var shadowPortalLooks = [[String: Int](), [String: Int]()]
    var shadowLastLook = -Double.infinity
    /// Since the last portal look: the shadow's mode on it, and its first
    /// look at the active rate after it, with why.
    var shadowAtPortal: [String?] = [nil, nil]
    var shadowFirstActive: [(time: Double, reason: String)?] = [nil, nil]
    /// The grids over the regions a picture keeps, from the decoded frame;
    /// the app builds them from the capture's planes.
    func keptSignature(_ image: CGImage) -> [StillSignature]? {
        var signatures: [StillSignature] = []
        for rect in PortalScreenReader.keptRects(width: image.width, height: image.height) {
            guard let crop = try? ImageDecoder.decodeColor(image, in: rect) else { return nil }
            let grid = PortalPictureKeeper<PortalScreenPicture>.grid(width: crop.width, height: crop.height)
            guard let signature = StillSignature(rgb: crop.pixels, width: crop.width, rows: 0..<crop.height,
                                                 frameWidth: image.width, frameHeight: image.height,
                                                 columns: grid.columns, gridRows: grid.rows) else { return nil }
            signatures.append(signature)
        }
        return signatures
    }
    /// The gear deliveries the app makes on this frame, at `time`: a closed
    /// group of a hack, or a hack's wait ended without one.
    func noteGearDeliveries(at time: Double) {
        for group in gearGroups[scannedGearGroups...] {
            if let hack = group.hackID, keptClaims[hack] != nil, keptClaims[hack]?.deliveredAt == nil {
                keptClaims[hack]?.deliveredAt = time
            }
        }
        scannedGearGroups = gearGroups.count
        let gearEvents = gearSession.events
        for event in gearEvents[scannedGearEvents...]
            where ["waitTimeout", "frameGap", "queueLimit", "captureStopped", "endOfStream"].contains(event.reason) {
            if let hack = event.hackID, keptClaims[hack] != nil, keptClaims[hack]?.deliveredAt == nil {
                keptClaims[hack]?.deliveredAt = time
            }
        }
        scannedGearEvents = gearEvents.count
    }
    /// A claim's reads through a fresh observer, claimed at its hack's start
    /// as a lane read's would be.
    func finishKeptClaim(_ hack: Int, reads: [PortalScreenEvidence], at time: Double) {
        guard let claim = keptClaims.removeValue(forKey: hack) else { return }
        var observer = logic.makePortalObserver()
        for read in reads { observer.accept(read) }
        if let screen = observer.claim(at: claim.startedAt) { portalScreens[hack] = screen }
        if let delivered = claim.deliveredAt, time > delivered { lazyCounts.levelsAfterGear += 1 }
        lazyHacks[hack]?["reads"] = reads.count
        lazyHacks[hack]?["resolvedAt"] = time
        lazyHacks[hack]?["gearDeliveredAt"] = claim.deliveredAt ?? NSNull()
        lazyHacks[hack]?["attached"] = portalScreens[hack] != nil
    }
    /// Claims whose reads are done or that the keeper dropped. No gear waits
    /// for them.
    func settleKeptClaims(at time: Double) {
        noteGearDeliveries(at: time)
        for hack in keptClaims.keys.sorted() {
            if portalKeeper.isDone(hack) {
                finishKeptClaim(hack, reads: portalKeeper.resolve(hack) ?? [], at: time)
            } else if !portalKeeper.hasClaim(hack) {
                finishKeptClaim(hack, reads: [], at: time)
            }
        }
    }
    /// One frame for both shadow paces, after its analysis: the 20-Hz look,
    /// each pace's decision, and whether it would have analysed the frame.
    /// The activity a pace is told is its own last analysed frame's, as the
    /// app's `paceBusy` is.
    func shadowStep(at time: Double, gate: LumaGateReading?, inHack: Bool, activity: [Bool], portal: Bool) {
        guard time < shadowLastLook || time - shadowLastLook >= 0.049 else { return }
        shadowLastLook = time
        for arm in 0..<2 {
            let decision = shadowPaces[arm].decide(at: time, gate: gate, busy: shadowBusy[arm], inHack: inHack,
                                                   constrained: false)
            guard time < shadowLastSample[arm] || time - shadowLastSample[arm] >= decision.interval else { continue }
            shadowLastSample[arm] = time
            shadowBusy[arm] = activity[arm]
            shadowAnalysed[arm] += 1
            if portal {
                shadowPortalLooks[arm][decision.mode.rawValue, default: 0] += 1
                shadowAtPortal[arm] = decision.mode.rawValue
                shadowFirstActive[arm] = nil
            } else if shadowAtPortal[arm] != nil, shadowFirstActive[arm] == nil, decision.mode == .active {
                let reason = shadowPaces[arm].switchedScreen ? "screenSwitch"
                    : shadowPaces[arm].enteredCandidate ? "candidateEntry" : "evidence"
                shadowFirstActive[arm] = (time, reason)
            }
        }
    }

    for (index, url) in options.frames.enumerated() {
        let time = sourceTimes?[index] ?? Double(index) * options.interval
        if options.constrained {
            let policy = AnalysisRateController.Policy()
            guard time < lastLooked || time - lastLooked >= policy.activeInterval else { continue }
            lastLooked = time
            // The new-panel lane: the full rate while a gear panel shows (rejected
            // candidates are not modelled).
            let interval = (!gearOnly && inHack(at: time)) || (lane103 && lastAnalysedShowedGear)
                ? policy.activeInterval : policy.constrainedActiveInterval
            guard time < lastSample || time - lastSample >= interval else { continue }
            lastSample = time
        }
        analysedFrames += 1
        let gearGap = lastFrameTime.map { time - $0 > options.gearGap } ?? false
        if options.gearMode != "off", gearSession.prepareFrame(at: time, continuityLost: gearGap) {
            portalLimiter.reset()
            gearLimiter.reset(); gearSettleFrame = nil
            // Match live invalidation before draining a pre-gap OCR result.
            if let request = pending?.0, request.mode == .gear {
                textSchedule.finish(request)
                pending = nil; pendingUntitledPanel = false; pendingCancelledAt = nil; pendingGearReissued = false
            }
            if let closed = gearTracker.loseContinuity(at: time) {
                gearGroups.append(gearSession.close(closed))
            }
        }
        while probes.count < probeTimes.count, probeTimes[probes.count] < time {
            probes.append(probe(at: probeTimes[probes.count], frameTime: lastFrameTime))
        }
        lastFrameTime = time
        let data = try Data(contentsOf: url)
        guard let image = ImageDecoder.cgImage(from: data) else {
            FileHandle.standardError.write(Data("cannot decode \(url.lastPathComponent)\n".utf8))
            continue
        }
        let input = FrameInput(planes: nil, time: time) { image }
        if gearOnly {
            consumePending(at: time)
            let gearBounds = try engine.analyze(input, request: FrameAnalysisRequest(
                assistsGlyphs: false, searchesArray: false, checksGear: true, checksPortal: false,
                readsStrip: false)).gearBounds
            lastAnalysedShowedGear = gearBounds != nil
            if gearBounds != nil { gearPanelFrameTimes.append(time) }
            if let closed = gearTracker.observe(at: time, panelCandidate: gearBounds != nil,
                                                pendingReadSourceTime: pending?.3?.sourceTime) {
                gearGroups.append(gearSession.close(closed))
            }
            observeGearPanel(gearBounds, at: time)
            let settled = gearSettleLook(image, bounds: gearBounds, at: time)
            countdownTracker.expire(at: time)
            let countdown = gearBounds == nil ? try countdownRequest(image, at: time) : nil
            if gearBounds != nil || countdown != nil,
               let request = textSchedule.take(at: time, panelCandidate: false, resultEligible: false,
                                               minimumInterval: laneInterval,
                                               gearCandidate: gearBounds != nil, countdownCandidate: countdown != nil,
                                               readsHeader: false,
                                               gearInterval: gearInterval, gearPanelPace: gearPanelPace()) {
                if request.mode == .countdown, let countdown {
                    try takeCountdown(countdown, image, at: time)
                    pending = (request, nil, nil, nil, nil)
                } else if let gearBounds {
                    if settled == nil { ocrCounts[request.mode.rawValue, default: 0] += 1 }
                    try takeGear(request, image, bounds: gearBounds, settled: settled, at: time)
                }
                consumePending(at: time)
            }
            gearSession.observe(at: time, hackID: 0, inputVisible: false, gameProgressVisible: gearBounds != nil)
            continue
        }
        if options.commandMode != "off" {
            // As live: a gap may hide a notice, so it makes commands uncertain.
            if gearGap { commands.interrupt(at: time); commandScreen.stop() }
            if commandScreen.watching, let band = image.cropping(to: CommandNoticeDetector.band(width: image.width, height: image.height)) {
                try commands.observe(band: band, at: time)
            }
            if options.commandMode == "exhaustive" {
                while let frame = commands.take(at: time) {
                    acceptCommand(frame, try CommandNoticeReader.read(frame, languages: languages, logic: commandLogic))
                }
            }
        }
        let readsPanels = options.gearMode != "off"
        // Fresh fits on every frame are the recognizer's own rule, outside
        // the engine's session: the array search is left to it then.
        let analysis = try engine.analyze(input, request: FrameAnalysisRequest(
            assistsGlyphs: true, searchesArray: !ablations.contains(.calibrationCache), checksGear: readsPanels,
            checksPortal: readsPanels, readsStrip: true))
        let observation = ablations.contains(.calibrationCache)
            ? freshFitRecognizer.calibrateAndObserve(try ImageDecoder.decode(image))
            : analysis.observation

        var slots: SlotStripReading?
        var rejection: SlotStripRejection?
        let timerVisible = !ablations.contains(.timer) && analysis.hasInputTimerBar
        if let reading = analysis.slots, !ablations.contains(.strip) {
            switch reading {
            case .success(let reading): slots = Ablation.reading(reading, under: ablations)
            case .failure(let failure):
                rejection = failure
                slotRejections[failure.rawValue, default: 0] += 1
            }
        }
        // As the full strip and the countdown, under the same ablations.
        let partialSlots = ablations.contains(.strip) ? nil : analysis.slotCover?.row
        let partialTimerVisible = !ablations.contains(.timer) && analysis.slotCover?.hasPartialInputTimerBar == true
        if analysis.slotCover != nil {
            windowCover.frames += 1
            if partialSlots != nil { windowCover.rows += 1 }
            if partialTimerVisible { windowCover.timers += 1 }
        }
        let panelCandidate = analysis.resultCandidate
        if portalSettle, readsPanels {
            if let faction = analysis.portalFaction {
                portalLimiter.candidate(at: time, faction: faction)
            } else {
                portalLimiter.absent(at: time)
            }
        }
        consumePending(at: time)
        let gearBounds = readsPanels ? analysis.gearBounds : nil
        lastAnalysedShowedGear = gearBounds != nil
        if gearBounds != nil { gearPanelFrameTimes.append(time) }
        // `lazyPortalLevel` reads no portal screen on view.
        let portalWanted = !lazyPortal && (!portalSettle || portalLimiter.wantsRead(at: time))
        if readsPanels, analysis.portalCandidate, !portalWanted { portalHeld += 1 }
        let portalCandidate = readsPanels && analysis.portalCandidate && portalWanted
        if options.gearMode != "off" {
            if let closed = gearTracker.observe(at: time, panelCandidate: gearBounds != nil,
                                                pendingReadSourceTime: pending?.3?.sourceTime) {
                gearGroups.append(gearSession.close(closed))
            }
            if options.gearMode == "exhaustive", let gearBounds {
                if let settled = gearSettleLook(image, bounds: gearBounds, at: time) {
                    gearHeld += 1
                    acceptGear(settled)
                } else {
                    noteGearFrame(image, bounds: gearBounds, at: time)
                    let reading = try GearDropScreenReader.reading(image, bounds: gearBounds, sourceTime: time,
                                                                   titleMemory: gearTitleMemory, languages: languages,
                                                                   retries: !options.constrained,
                                                                   rereadsUnreadableRows: true, lean: leanGearRead,
                                                                   settlesLanguage: settlesGearLanguage,
                                                                   logic: gearLogic)
                    noteWithheld(reading.withheld)
                    let evidence = reading.evidence
                    acceptGear(evidence)
                    noteGearRead(evidence, accepted: gearTracker.readingDisposition == .accepted)
                }
            } else if options.gearMode == "exhaustive", gearSettle {
                gearLimiter.reset()
            }
            if options.gearMode == "exhaustive", portalCandidate {
                let screen = try portalReader.read(image, sourceTime: time)
                portalObserver.accept(screen); portalReadings.append(screen)
                if portalSettle { portalLimiter.accept(screen) }
            }
        }
        var header: HeaderReading?
        if options.resultMode == "off" && options.gearMode != "live" && options.commandMode != "live" {
            if !ablations.contains(.header) { header = try await headerRecognizer.read(image, sourceTime: time) }
        } else if options.resultMode == "exhaustive" && options.gearMode != "live" && options.commandMode != "live" {
            if !ablations.contains(.header) { header = try await headerRecognizer.read(image, sourceTime: time) }
            let resultStopped = resultStageGateEnabled && ResultStageGate.shouldStopReading(resultSession.tracker?.result)
            let settledResult = resultStopped ? nil : resultSettleLook(image, panelCandidate: panelCandidate, at: time)
            if panelCandidate, !resultStopped, let context = resultSession.context {
                if let settledResult {
                    resultHeld += 1
                    resultSession.accept(settledResult); resultReadings.append(settledResult.diagnosticRow)
                } else {
                    noteResultFrame(image, at: time)
                    let result = resultStageGateEnabled
                        ? try resultStageGate.read(image, context: context, sourceTime: time, languages: languages,
                                                   parsers: logic.resultTextParser)
                        : try ResultScreenReader.read(image, context: context, sourceTime: time,
                                                      languages: languages, parsers: logic.resultTextParser)
                    resultSession.accept(result); resultReadings.append(result.diagnosticRow)
                    if resultStageGateEnabled {
                        resultStageGate.noteTrackerState(resultSession.tracker?.result)
                    }
                    noteResultRead(result)
                }
            } else if panelCandidate, resultStopped {
                resultStageGate.recordStoppedSkip()
            }
        } else {
            // Constrained, as the app with power saving: headers every 1 s
            // outside a hack and 0.2 s in one (AnalysisRateController).
            let headerInterval = options.constrained
                ? AnalysisRateController.headerInterval(mode: .active, inHack: inHack(at: time), constrained: true) : nil
            if options.gearMode == "live" { observeGearPanel(gearBounds, at: time) }
            let settled = options.gearMode == "live" ? gearSettleLook(image, bounds: gearBounds, at: time) : nil
            let resultStopped = resultStageGateEnabled && ResultStageGate.shouldStopReading(resultSession.tracker?.result)
            let offersResult = panelCandidate && !resultStopped
            if panelCandidate, resultStopped { resultStageGate.recordStoppedSkip() }
            let settledResult = (options.resultMode != "off" && !resultStopped)
                ? resultSettleLook(image, panelCandidate: panelCandidate, at: time) : nil
            countdownTracker.expire(at: time)
            let countdown = try countdownRequest(image, at: time)
            // A kept picture's read, as the app's: the lane's portal turn,
            // ahead of a header-only read, only outside a hack and its signs,
            // a result or gear panel, an open drop group and any command or
            // countdown.
            let hackSignNow = slots != nil || timerVisible || partialTimerVisible
                || (observation?.calibration != nil
                    && engine.sessionValidatedAt.map { time >= $0 && time - $0 <= 1.0 } == true)
            var keptRead: PortalPictureKeeper<PortalScreenPicture>.Read?
            if lazyPortal, let due = portalKeeper.nextRead() {
                // What holds a due read back, the first that does, counted
                // per look.
                let blocker = inHack(at: time) ? "inHack" : hackSignNow ? "hackSign"
                    : panelCandidate ? "resultPanel" : gearBounds != nil ? "gearPanel"
                    : gearTracker.isObserving ? "gearObserving"
                    : options.commandMode != "off" && !commands.queue.isEmpty ? "command"
                    : countdown != nil ? "countdown" : pending != nil ? "laneBusy" : nil
                if let blocker { lazyBlocked[blocker, default: 0] += 1 } else { keptRead = due }
            }
            let finalHexWakeup: Bool
            if resultStageGateEnabled, offersResult, pending == nil,
               options.resultMode != "off", let context = resultSession.context,
               resultStageGate.shouldCheckFinalRevealWakeup(for: context, at: time, minimumInterval: laneInterval) {
                finalHexWakeup = ResultScreenReader.finalAppearance(in: image, count: context.glyphs.count) != .unreadable
            } else {
                finalHexWakeup = false
            }
            let wakeupRequest: GameTextSchedule.Request?
            if finalHexWakeup, let context = resultSession.context {
                if let taken = textSchedule.take(at: time, panelCandidate: true, resultEligible: true,
                                                 minimumInterval: 0, gearCandidate: false,
                                                 headerPriority: tracker.state == .presenting || tracker.state == .input,
                                                 portalCandidate: false, commandCandidate: false,
                                                 countdownCandidate: false, readsHeader: false,
                                                 headerInterval: nil, gearInterval: gearInterval, gearPanelPace: nil,
                                                 admitsHeader: { false }) {
                    resultStageGate.noteFinalRevealWakeup(for: context, at: time)
                    wakeupRequest = taken
                } else {
                    resultStageGate.noteResultUnavailable()
                    wakeupRequest = nil
                }
            } else {
                wakeupRequest = nil
            }
            if let read = keptRead,
               let request = textSchedule.take(at: time, panelCandidate: false, resultEligible: false,
                                               minimumInterval: laneInterval, portalCandidate: true,
                                               readsHeader: false) {
                portalKeeper.started(read)
                pendingKeptRead = read
                lazyCounts.reads += 1
                let evidence = try? portalReader.read(read.picture)
                if evidence == nil { lazyCounts.failed += 1 }
                pending = (request, nil, nil, nil, evidence)
                consumePending(at: time)
            } else if let request = wakeupRequest ?? textSchedule.take(at: time, panelCandidate: offersResult,
                                               resultEligible: options.resultMode != "off" && resultSession.context != nil,
                                               minimumInterval: laneInterval,
                                               gearCandidate: options.gearMode == "live" && gearBounds != nil,
                                               headerPriority: tracker.state == .presenting || tracker.state == .input,
                                               portalCandidate: options.gearMode == "live" && portalCandidate,
                                               commandCandidate: options.commandMode == "live" && !commands.queue.isEmpty
                                                   && tracker.state != .presenting && tracker.state != .input,
                                               countdownCandidate: countdown != nil,
                                               headerInterval: headerInterval,
                                               gearInterval: gearInterval, gearPanelPace: gearPanelPace()) {
                let reissued = request.mode == .gear ? settled != nil : request.mode == .result && settledResult != nil
                if !reissued, request.mode != .countdown { ocrCounts[request.mode.rawValue, default: 0] += 1 }
                if request.mode == .countdown, let countdown {
                    try takeCountdown(countdown, image, at: time)
                    pending = (request, nil, nil, nil, nil)
                } else if request.mode == .result, let settledResult {
                    resultHeld += 1
                    pendingResultReissued = true
                    pending = (request, nil, settledResult, nil, nil)
                } else if request.mode == .result, let context = resultSession.context {
                    noteResultFrame(image, at: time)
                    let evidence = resultStageGateEnabled
                        ? try resultStageGate.read(image, context: context, sourceTime: time, languages: languages,
                                                   parsers: logic.resultTextParser)
                        : try ResultScreenReader.read(image, context: context, sourceTime: time, languages: languages,
                                                      parsers: logic.resultTextParser)
                    pending = (request, nil, evidence, nil, nil)
                } else if request.mode == .gear, let gearBounds {
                    try takeGear(request, image, bounds: gearBounds, settled: settled, at: time)
                } else if request.mode == .portal {
                    pending = (request, nil, nil, nil, try portalReader.read(image, sourceTime: time))
                } else {
                    if request.mode == .command, let frame = commands.take(at: time) {
                        pendingCommand = (frame, try CommandNoticeReader.read(frame, languages: languages, logic: commandLogic))
                    }
                    pending = (request, ablations.contains(.header) ? nil : try await headerRecognizer.read(image, sourceTime: time), nil, nil, nil)
                }
                consumePending(at: time)
            }
            if let cachedHeader, time - cachedHeader.sourceTime <= 0.35 { header = cachedHeader }
        }
        if let header { headerCounts[header.phase.rawValue, default: 0] += 1 }

        let layoutConsistent = ablations.contains(.layoutCheck)
            || (observation?.calibration.map(layout.isConsistent) ?? false)
        let evidence = FrameEvidence(
            sessionID: sessionID, time: time, header: header, slots: slots, slotRejection: rejection,
            shape: observation.map(shapeAblator.evidence) ?? .unavailable,
            hasValidCalibration: observation?.calibration != nil && layoutConsistent,
            hasInputTimerBar: timerVisible, partialSlots: partialSlots, hasPartialInputTimerBar: partialTimerVisible)
        let inHackBeforeEvidence = lazyPortal && inHack(at: time)
        let produced = tracker.accept(evidence)
        if options.commandMode != "off" {
            for event in produced where event.kind == .hackStarted { commands.bind(hackID: event.hackID) }
            switch commandScreen.observe(at: time, calibrated: evidence.hasValidCalibration,
                                         commandPhase: !evidence.hasInputTimerBar
                                            && tracker.state != .presenting && tracker.state != .input,
                                         complete: true) {
            case .interrupt: commands.interrupt(at: time)
            case .cancel: commands.cancel()
            case .none: break
            }
            if !evidence.hasValidCalibration { try commands.observeMode(in: image, at: time, panelShowing: false) }
        }
        if options.gearMode != "off" {
            if lazyPortal {
                let freshFit = evidence.hasValidCalibration
                    && engine.sessionValidatedAt.map { time >= $0 && time - $0 <= 1.0 } == true
                let notice = options.commandMode != "off" && commands.showsNotice
                let hackSign = inHack(at: time) || freshFit || slots != nil || timerVisible || partialTimerVisible || notice
                let gate = LumaGate().read(try ImageDecoder.decode(image))
                if let faction = analysis.portalFaction {
                    let signature = keptSignature(image)
                    var look: [String: Any] = ["time": time, "faction": faction.rawValue]
                    if let signature, let last = lastPortalSignature, let lastTime = lastPortalLookAt,
                       time - lastTime <= 0.3,
                       let change = PortalPictureKeeper<PortalScreenPicture>.difference(signature, last) {
                        look["change"] = change
                    }
                    if othersSincePortal.looks > 0 {
                        look["othersBefore"] = othersSincePortal.looks
                        look["brightBefore"] = othersSincePortal.bright
                        look["signsBefore"] = othersSincePortal.signs
                        if let signature, let last = lastPortalSignature,
                           let change = PortalPictureKeeper<PortalScreenPicture>.difference(signature, last) {
                            look["changeAcross"] = change
                        }
                    }
                    othersSincePortal = (0, 0, 0)
                    portalKeeper.portalLook(at: time, faction: faction, signature: signature) {
                        let picture = portalReader.picture(of: image, sourceTime: time)
                        if let picture { lazyCounts.kept += 1; lazyCounts.keptBytes = max(lazyCounts.keptBytes, picture.byteCount) }
                        look["kept"] = picture != nil
                        return picture
                    }
                    look["steady"] = portalKeeper.kept.last?.steady ?? false
                    lazyLooks.append(look)
                    lastPortalSignature = signature
                    lastPortalLookAt = time
                    firstSignAfterPortal = nil
                } else {
                    if hackSign, firstSignAfterPortal == nil, lastPortalLookAt != nil { firstSignAfterPortal = time }
                    othersSincePortal.looks += 1
                    if gate?.isCandidate == false { othersSincePortal.bright += 1 }
                    if hackSign { othersSincePortal.signs += 1 }
                    portalKeeper.otherLook(at: time, hackSign: hackSign, bright: gate?.isCandidate == false)
                }
                let others = gearBounds != nil || gearTracker.isObserving || panelCandidate || slots != nil
                    || timerVisible || partialTimerVisible || freshFit || notice
                shadowStep(at: time, gate: gate, inHack: inHackBeforeEvidence,
                           activity: [others || analysis.portalCandidate, others], portal: analysis.portalCandidate)
            }
            for event in produced where event.kind == .hackStarted {
                if lazyPortal {
                    let pictures = portalKeeper.kept.map { ["time": $0.time, "steady": $0.steady] as [String: Any] }
                    let claimed = portalKeeper.claim(hackID: event.hackID, at: event.time)
                    if claimed { keptClaims[event.hackID] = (event.time, nil) }
                    lazyHacks[event.hackID] = [
                        "hackID": event.hackID, "startedAt": event.time, "claimed": claimed,
                        "pictures": claimed ? pictures : [],
                        "lastPortalLook": lastPortalLookAt ?? NSNull(), "firstSign": firstSignAfterPortal ?? NSNull(),
                        "paces": (0..<2).map { arm -> [String: Any] in
                            ["arm": arm == 0 ? "portalActive" : "lazy", "atLastPortalLook": shadowAtPortal[arm] ?? NSNull(),
                             "firstActiveAfter": shadowFirstActive[arm]?.time ?? NSNull(),
                             "reason": shadowFirstActive[arm]?.reason ?? NSNull()]
                        }]
                    lastPortalLookAt = nil; firstSignAfterPortal = nil
                    shadowAtPortal = [nil, nil]; shadowFirstActive = [nil, nil]
                    continue
                }
                if let screen = portalObserver.claim(at: event.time) { portalScreens[event.hackID] = screen }
                portalLimiter.reset()
            }
            if tracker.state == .input, tracker.hackID > 0, let count = tracker.expectedSlotCount, count > 0 {
                glyphCounts[tracker.hackID] = count
            }
            gearSession.observe(at: time, hackID: tracker.hackID,
                inputVisible: timerVisible || slots?.highlightedIndex != nil,
                gameProgressVisible: panelCandidate || gearBounds != nil, inputPhase: tracker.state)
            if let result = resultSession.tracker?.result { gearSession.accept(result) }
            if lazyPortal { settleKeptClaims(at: time) }
        }
        lastTimerVisible = timerVisible
        let oldComparison = resultSession.comparison
        if let retired = resultSession.observe(evidence, presentation: tracker, panelCandidate: panelCandidate,
                                               imageAnalyzed: true, commands: options.commandMode == "off" ? nil : commands.summary(hackID: tracker.hackID)) {
            resultSummaries.append(summary(retired, comparison: oldComparison))
        }
        let checks = validator.accept(evidence, tracker: tracker, edgeEvidence: observation?.evidence ?? [])
        resultSession.accept(checks)
        inputEvents += checks.map(\.diagnosticRow)
        for check in checks {
            guard let result = check.result else { continue }
            // A verdict shown while the window is open is reported again,
            // possibly withdrawn, when the window ends. Count each attempt once.
            if check.kind == .finished { inputResults.append(result) }
            if !options.quiet {
                print("input slot \(result.slotIndex + 1) \(check.kind.rawValue): \(result.verdict.rawValue) \(result.reason?.rawValue ?? "")")
            }
        }
        events += produced
        phaseSources[tracker.phaseSource.rawValue, default: 0] += 1
        if tracker.indicatorsObstructed { obstructedFrames += 1 }
        if !options.quiet {
            for event in produced {
                let slot = event.slotIndex.map { " slot \($0 + 1)" } ?? ""
                let glyph = event.glyph.map { " \($0.name)" } ?? ""
                print(String(format: "%7.3f  %-22@%@%@  %@", time, event.kind.rawValue as NSString,
                             slot, glyph, event.reason))
            }
        }
    }

    consumePending(at: lastFrameTime ?? 0)
    if options.gearMode != "off" {
        if let closed = gearTracker.finish(at: lastFrameTime ?? 0, reason: "endOfStream") {
            gearGroups.append(gearSession.close(closed))
        }
        gearSession.invalidate(at: lastFrameTime ?? 0, reason: "endOfStream")
    }
    if lazyPortal {
        // As the app's close: a kept read in flight is taken, and the claims
        // still waiting are read now, off the lane.
        let end = lastFrameTime ?? 0
        if pendingKeptRead != nil { consumePending(at: .infinity) }
        noteGearDeliveries(at: end)
        while let read = portalKeeper.nextRead() {
            portalKeeper.started(read)
            lazyCounts.reads += 1
            let evidence = try? portalReader.read(read.picture)
            if evidence == nil { lazyCounts.failed += 1 }
            portalKeeper.finished(read, evidence: evidence)
        }
        for hack in keptClaims.keys.sorted() {
            if !portalKeeper.isDone(hack) { lazyCounts.abandoned += 1 }
            finishKeptClaim(hack, reads: portalKeeper.resolve(hack) ?? portalKeeper.abandon(hack) ?? [], at: end)
        }
    }
    let finalChecks = validator.finish(at: lastFrameTime ?? 0)
    resultSession.accept(finalChecks)
    resultSession.finish(at: lastFrameTime ?? 0, reason: "endOfStream")
    if let result = resultSession.tracker?.result { resultSummaries.append(summary(result, comparison: resultSession.comparison)) }
    inputEvents += finalChecks.map(\.diagnosticRow)
    inputResults += finalChecks.filter { $0.kind == .finished }.compactMap(\.result)

    while probes.count < probeTimes.count {
        probes.append(probe(at: probeTimes[probes.count], frameTime: lastFrameTime))
    }

    let observed = tracker.slots.map { $0.glyph?.name }
    let outlook = predictor?.outlook(observed: tracker.confirmedPrefix,
                                     expectedLength: tracker.expectedSlotCount) ?? .unavailable
    var report: [String: Any] = [
        "resultSampling": ["mode": options.resultMode, "simulatedLatency": options.ocrLatency, "requests": ocrCounts],
        "resultReadings": resultReadings, "results": resultSummaries,
        "inputChecks": inputResults.map(\.diagnosticRow),
        "inputEvents": inputEvents,
        "inputSummary": [
            "matched": inputResults.filter { $0.verdict == .matched }.count,
            "differs": inputResults.filter { $0.verdict == .differs }.count,
            "unavailable": inputResults.filter { $0.verdict == .unavailable }.count,
            "unavailableReasons": Dictionary(grouping: inputResults.compactMap { $0.reason?.rawValue }, by: { $0 }).mapValues(\.count)
        ],
        "frames": options.frames.count,
        "trackingState": tracker.state.rawValue,
        "hacks": tracker.hackID,
        "expectedSlotCount": tracker.expectedSlotCount ?? -1,
        "slots": tracker.slots.map { slot -> [String: Any] in
            var row: [String: Any] = ["index": slot.index, "status": slot.status.rawValue,
                                      "samples": slot.sampleCount]
            if let glyph = slot.glyph { row["glyph"] = glyph.name }
            if !slot.alternatives.isEmpty { row["alternatives"] = slot.alternatives.map(\.name) }
            if let reason = slot.boundaryReason { row["boundaryReason"] = reason }
            return row
        },
        "confirmedPrefix": tracker.confirmedPrefix.map(\.name),
        "prediction": ["state": outlook.state.rawValue, "candidates": outlook.candidateCount,
                       "predictedSuffix": outlook.predictedSuffix.map(\.name)],
        "headerPhases": headerCounts,
        "phaseSources": phaseSources, "commandReadings": commandReadings,
        "gameLanguage": languages.current.rawValue,
        "indicatorsObstructedFrames": obstructedFrames,
        "usesSourceTimestamps": sourceTimes != nil,
        "slotRejections": slotRejections,
        "commits": events.filter { $0.kind == .slotCommitted }.count,
        "inferredEntries": events.filter { $0.kind == .slotInferred }.count,
        "ablations": ablations.map(\.rawValue).sorted(),
        "probes": probes,
        "events": events.map { event -> [String: Any] in
            ["time": event.time, "kind": event.kind.rawValue, "hackID": event.hackID,
             "slotIndex": event.slotIndex ?? NSNull(), "glyph": event.glyph?.name ?? NSNull(),
             "reason": event.reason]
        }
    ]

    // Only off the default, so a baseline report is byte for byte unchanged.
    if options.engine != .swift || !options.cuts.isEmpty {
        report["engine"] = options.engine.rawValue
        report["cuts"] = options.cuts.map(\.rawValue).sorted()
    }
    // Only when seen, so a report without our window is unchanged.
    if windowCover.frames > 0 {
        report["windowCover"] = ["frames": windowCover.frames, "rows": windowCover.rows, "timers": windowCover.timers]
    }
    if portalSettle || lazyPortal { report["portalHeld"] = portalHeld }
    if lazyPortal {
        report["lazyPortal"] = [
            "picturesKept": lazyCounts.kept, "largestPictureBytes": lazyCounts.keptBytes,
            "reads": lazyCounts.reads, "failedReads": lazyCounts.failed,
            "claimsAbandoned": lazyCounts.abandoned, "levelsAfterGear": lazyCounts.levelsAfterGear,
            "readsWaited": lazyBlocked,
            "hacks": lazyHacks.keys.sorted().compactMap { lazyHacks[$0] },
            "looks": lazyLooks,
            "shadowPaces": (0..<2).map { arm -> [String: Any] in
                ["arm": arm == 0 ? "portalActive" : "lazy", "analysedFrames": shadowAnalysed[arm],
                 "portalLooks": shadowPortalLooks[arm]]
            }
        ] as [String: Any]
    }
    if gearSettle { report["gearHeld"] = gearHeld }
    if resultSettle { report["resultHeld"] = resultHeld }
    if leanGearRead || settlesGearLanguage {
        var withheld: [String: Int] = [:]
        if leanGearRead {
            withheld["redRows"] = gearWithheld.redRows
            withheld["emptyCells"] = gearWithheld.emptyCells
            withheld["quantities"] = gearWithheld.quantities
        }
        if settlesGearLanguage { withheld["languageSweeps"] = gearWithheld.languageSweeps }
        report["gearWithheld"] = withheld
    }
    if options.logic != .swift { report["logic"] = logic.name }
    // Only when read, so a report without the game's countdowns is unchanged.
    if !countdownReadings.isEmpty { report["countdownReadings"] = countdownReadings }
    if !countdownsStarted.isEmpty { report["countdowns"] = countdownsStarted }
    if options.countdownTrace { report["countdownTrace"] = countdownTrace }
    if options.gearMode != "off" {
        report["gearSampling"] = ["mode": options.gearMode, "simulatedLatency": options.ocrLatency,
                                  "constrained": options.constrained, "analysedFrames": analysedFrames,
                                  "titlePassCost": options.titlePassCost, "titlePasses": titlePassCount,
                                  "chargedGearSeconds": chargedGearSeconds,
                                  "extraTitleSeconds": options.extraTitleSeconds ?? NSNull(),
                                  "titleSeconds": options.titleSeconds ?? NSNull(),
                                  "extraTitlePasses": extraTitlePassCount,
                                  "gearLane": options.gearLane, "cancelLatency": options.cancelLatency,
                                  "gearCancels": gearCancels, "gearPanelFrameTimes": gearPanelFrameTimes]
        report["gearReadPasses"] = gearReadPasses
        report["gearGroups"] = try gearGroups.map { group -> [String: Any] in
            guard var row = try encoded(group) as? [String: Any] else {
                throw NSError(domain: "GlyphReplay", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "a gear group did not encode as a JSON object"])
            }
            row["recognizedQuantity"] = group.recognizedQuantity
            row["unidentifiedQuantity"] = group.unidentifiedQuantity
            row["bothPanelsRead"] = group.bothPanelsRead
            row["dropReadInFull"] = group.dropReadInFull
            return row
        }
        report["gearReadings"] = try encoded(gearReadings)
        report["gearEvents"] = try encoded(gearSession.events)
        report["portalReadings"] = try encoded(portalReadings)
        report["portalLevels"] = try Set(portalScreens.keys).union(glyphCounts.keys).sorted().compactMap { hack -> [String: Any]? in
            // As live when commands are read; without them, as before.
            let settled = options.commandMode == "off" || commands.summary(hackID: hack).settlesGlyphCount
            guard let estimate = logic.portalLevelEstimate(portalScreens[hack], glyphCounts[hack], settled),
                  var row = try encoded(estimate) as? [String: Any] else { return nil }
            row["hackID"] = hack
            return row
        }
    }
    var failures: [String] = []
    if !options.expectedBonuses.isEmpty {
        let result = resultSession.tracker?.result
        if result?.finalHackingBonus != options.expectedBonuses[0] || result?.finalSpeedBonus != options.expectedBonuses[1] {
            failures.append("final bonuses do not match annotation")
        }
    }
    if options.expectCorrectInput, inputResults.isEmpty {
        failures.append("correct-input baseline produced no input checks")
    }
    if options.expectCorrectInput, inputResults.contains(where: { $0.verdict == .differs }) {
        failures.append("correct-input baseline produced a differs verdict")
    }
    if !options.expected.isEmpty {
        let actual = observed.map { $0 ?? "?" }
        if actual != options.expected {
            failures.append("sequence: expected \(options.expected.joined(separator: ",")), "
                            + "got \(actual.joined(separator: ","))")
        }
    }
    if let expectedSlots = options.expectedSlotCount, tracker.expectedSlotCount != expectedSlots {
        failures.append("slot count: expected \(expectedSlots), got "
                        + (tracker.expectedSlotCount.map(String.init) ?? "unknown"))
    }
    report["failures"] = failures

    let json = try JSONSerialization.data(withJSONObject: report,
                                          options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: json, as: UTF8.self))
    emitVisionStatsIfEnabled()
    exit(failures.isEmpty ? 0 : 1)
}

final class ReplayVisionStats: @unchecked Sendable {
    static let shared = ReplayVisionStats()
    let enabled = ProcessInfo.processInfo.environment["DG_PRINT_TEXT_READS"] == "1"
    private let lock = NSLock()
    private var counts: [TextReadKind: Int] = [:]
    private var nanos: [TextReadKind: UInt64] = [:]

    func install() {
        guard enabled else { return }
        TextReadProbe.setObserver { kind, ns in
            self.lock.withLock {
                self.counts[kind, default: 0] += 1
                self.nanos[kind, default: 0] &+= ns
            }
        }
    }

    func emit() {
        guard enabled else { return }
        TextReadProbe.setObserver(nil)
        let summary = lock.withLock { () -> String in
            var parts: [String] = []
            var totalCalls = 0
            var totalMs = 0.0
            for kind in TextReadKind.allCases {
                let c = counts[kind, default: 0]
                guard c > 0 else { continue }
                let ms = Double(nanos[kind, default: 0]) / 1e6
                totalCalls += c; totalMs += ms
                parts.append("\(kind):\(c)(\(String(format: "%.0f", ms))ms)")
            }
            return "VISION_STATS total=\(totalCalls) (\(String(format: "%.0f", totalMs))ms) " + parts.joined(separator: " ")
        }
        FileHandle.standardError.write(Data((summary + "\n").utf8))
    }
}

func emitVisionStatsIfEnabled() { ReplayVisionStats.shared.emit() }

if #available(macOS 15.0, iOS 18.0, *) {
    ReplayVisionStats.shared.install()
    do {
        try await replay(options, glyphsURL: glyphsURL)
    } catch let error as ReplayError {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(2)
    }
} else {
    FileHandle.standardError.write(Data("glyph-replay needs macOS 15 or later for text recognition\n".utf8))
    exit(3)
}
