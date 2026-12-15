import Foundation
import Testing
@testable import GlyphRecognition
@testable import GlyphRecognitionCxx
@testable import GlyphRecognitionImages

/// When the hacked portal gives no items but the Glyph hack earns bonus
/// items, the game shows one drop panel whose title has two lines: the
/// portal's name, then the Bonus title. The effect line and the item rows sit
/// one title line lower than in an ordinary Bonus panel. Two session reports
/// read such a panel as a portal panel with two unreadable rows
/// and the items one row low, so its group never reached the waiting Glyph
/// hack. The line positions here are those Vision gave on the reports' full
/// frames (603x1311), centres measured from the detected panel top; the
/// portal's name is replaced with a placeholder.
@Suite("A Bonus title under the portal's name")
struct GearBonusTitleUnderNameTests {
    static let top = 0.28604118993135014

    /// A line whose centre is `center` below the panel's top.
    static func line(_ text: String, _ center: Double, x: Double, width: Double,
                     confidence: Double = 1) -> ResultTextLine {
        ResultTextLine(text: text, confidence: confidence, x: x, y: top + center - 0.009, width: width, height: 0.018)
    }

    static let name = line("Some Portal", 0.028, x: 0.391, width: 0.209)
    static func bonusTitle(_ text: String = "Bonus items:", at center: Double = 0.0557,
                           confidence: Double = 1) -> ResultTextLine {
        line(text, center, x: 0.378, width: 0.258, confidence: confidence)
    }
    static let effect = line("ITO EN (-) applied.", 0.0914, x: 0.345, width: 0.312)
    static let lowItem = line("L6 x3 XMP Burster", 0.1287, x: 0.12, width: 0.355)

    /// Session 1: the effect line and one item.
    static let oneItem = [name, bonusTitle(), effect, lowItem]
    static let oneItemBounds = GearDropPanelBounds(top: top, bottom: 0.4424103737604882)
    /// Session 2: the effect line and four items on two rows.
    static let fourItems = [name, bonusTitle(), effect,
                            line("L6 x2 Ultra Strike", 0.1285, x: 0.066, width: 0.391),
                            line("L7 x2 XMP Burster", 0.1285, x: 0.583, width: 0.352),
                            line("4 L6 x4 XMP Burster", 0.1636, x: 0.058, width: 0.42),
                            line("L5 x1 XMP Burster", 0.1639, x: 0.584, width: 0.344)]
    static let fourItemsBounds = GearDropPanelBounds(top: top, bottom: 0.4782608695652174)
    /// No effect line: the item takes the first row's place, one title line lower.
    static let noEffect = [name, bonusTitle(), line("L6 x3 XMP Burster", 0.0925, x: 0.12, width: 0.355)]
    static let noEffectBounds = GearDropPanelBounds(top: top, bottom: top + 0.13)

    static func entry(_ column: Int, _ row: Int, _ item: String, _ level: Int, _ quantity: Int) -> GearDropEntry {
        GearDropEntry(column: column, row: row, item: item, levelState: .known, level: level, quantity: quantity)
    }

    static let arms: [(String, GearDropScreenReader.Logic)] = [("swift", .swift), ("cpp", CxxGearTests.cxxReaderLogic)]

    // MARK: - The parser

    @Test("The panel reads as a Bonus panel with its effect and the items from the rows an ordinary one has",
          arguments: ["swift", "cpp"])
    func bonusPanel(_ arm: String) throws {
        let parser = try #require(Self.arms.first { $0.0 == arm }).1.textParser(.english)
        let cases: [([ResultTextLine], GearDropPanelBounds, [GearDropEntry], [String]?, String)] = [
            (Self.oneItem, Self.oneItemBounds, [Self.entry(0, 1, "XMP Burster", 6, 3)], ["ITO EN (-)"], "one item"),
            (Self.fourItems, Self.fourItemsBounds,
             [Self.entry(0, 1, "Ultra Strike", 6, 2), Self.entry(1, 1, "XMP Burster", 7, 2),
              Self.entry(0, 2, "XMP Burster", 6, 4), Self.entry(1, 2, "XMP Burster", 5, 1)],
             ["ITO EN (-)"], "four items"),
            (Self.noEffect, Self.noEffectBounds, [Self.entry(0, 0, "XMP Burster", 6, 3)], nil, "no effect line"),
        ]
        for (lines, bounds, entries, effects, label) in cases {
            let read = parser.read(lines: lines, bounds: bounds, at: 1)
            #expect(read == GearDropFrameEvidence(sourceTime: 1, stage: .bonus, bounds: bounds, entries: entries,
                                                  unreadableRows: 0, effects: effects, titleLanguage: .english,
                                                  bodyOffset: 0.027), "\(arm) \(label): \(read)")
            #expect(read.bodyBounds == GearDropPanelBounds(top: bounds.top + 0.027, bottom: bounds.bottom))
            #expect(!parser.showsUntitledPanel(lines: lines, bounds: bounds, at: 1))
        }
    }

    /// Each game language's Bonus title as the game writes it.
    static let bonusTitles: [GameLanguage: String] = [
        .english: "Bonus items:", .simplifiedChinese: "奖励物品:", .traditionalChinese: "獎勵物品:",
        .japanese: "ボーナスアイテム:", .korean: "보너스 아이템:",
    ]

    @Test("The Bonus title on the second line in each game language names that language",
          arguments: GameLanguage.allCases)
    func everyLanguage(_ language: GameLanguage) throws {
        let title = try #require(Self.bonusTitles[language])
        #expect(GameText(language).title(title) == .bonus)
        for (arm, logic) in Self.arms {
            let read = logic.textParser(language).read(lines: [Self.name, Self.bonusTitle(title), Self.effect,
                                                                Self.lowItem], bounds: Self.oneItemBounds, at: 1)
            #expect(read.stage == .bonus && read.titleLanguage == language && read.bodyOffset == 0.027,
                    "\(arm) \(language): \(read)")
            #expect(read.entries == [Self.entry(0, 1, "XMP Burster", 6, 3)] && read.unreadableRows == 0
                        && read.effects == ["ITO EN (-)"], "\(arm) \(language): \(read)")
        }
    }

    /// The reads every negative case gave before this rule, written out.
    static let unchanged: [(lines: [ResultTextLine], bounds: GearDropPanelBounds, language: GameLanguage,
                            expected: GearDropFrameEvidence, label: String)] = {
        let b = oneItemBounds
        // As logged for both reports: two unreadable rows, the item one row low.
        let portalLow = GearDropFrameEvidence(sourceTime: 1, stage: .portal, bounds: b,
                                              entries: [entry(0, 2, "XMP Burster", 6, 3)], unreadableRows: 2)
        let ordinaryBounds = GearDropPanelBounds(top: top, bottom: 0.45156369183829137)
        let ordinaryRows = [line("L5 x4 Power Cube", 0.1014, x: 0.131, width: 0.335),
                            line("L6 x1 XMP Burster", 0.1014, x: 0.579, width: 0.348),
                            line("L5 x3 XMP Burster", 0.1371, x: 0.131, width: 0.347)]
        let ordinaryEntries = [entry(0, 1, "Power Cube", 5, 4), entry(1, 1, "XMP Burster", 6, 1),
                               entry(0, 2, "XMP Burster", 5, 3)]
        let rowZero = [line("L5 x4 Power Cube", 0.0655, x: 0.131, width: 0.335),
                       line("L6 x1 XMP Burster", 0.0655, x: 0.579, width: 0.348)]
        let shortBounds = GearDropPanelBounds(top: top, bottom: top + 0.095)
        return [
            ([name, line("Second Line", 0.0557, x: 0.38, width: 0.25), effect, lowItem], b, .english, portalLow,
             "a portal name wrapped to a second line"),
            ([name, bonusTitle(confidence: 0.6), effect, lowItem], b, .english, portalLow,
             "a Bonus title under the title floor"),
            ([name, bonusTitle("Bonvs items:"), effect, lowItem], b, .english, portalLow,
             "a near miss of the Bonus title"),
            ([name, bonusTitle("奖励物品:"), effect, lowItem], b, .english, portalLow,
             "another language's Bonus title"),
            ([name, bonusTitle(), line("Other", 0.056, x: 0.70, width: 0.1), effect, lowItem], b, .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .portal, bounds: b,
                                   entries: [entry(0, 2, "XMP Burster", 6, 3)], unreadableRows: 3),
             "a second line beside the Bonus title"),
            ([name, bonusTitle(at: 0.0611), effect, lowItem], b, .english, portalLow,
             "a Bonus title just below a second title line's place"),
            ([name, bonusTitle(at: 0.0655), line("L5 x3 XMP Burster", 0.1014, x: 0.131, width: 0.347)],
             GearDropPanelBounds(top: top, bottom: top + 0.12), .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .portal, bounds: GearDropPanelBounds(top: top, bottom: top + 0.12),
                                   entries: [entry(0, 1, "XMP Burster", 5, 3)], unreadableRows: 1),
             "a Bonus title where an ordinary portal panel's first row sits"),
            ([line("Bounty Claimed", 0.028, x: 0.36, width: 0.28), bonusTitle(), effect, lowItem], b, .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .excluded, bounds: b), "a Bounty title over a Bonus title"),
            ([line("Bonus items:", 0.0294, x: 0.372, width: 0.257), line("ITO EN (-) applied.", 0.064, x: 0.343, width: 0.314)]
                + ordinaryRows, ordinaryBounds, .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .bonus, bounds: ordinaryBounds, entries: ordinaryEntries,
                                   effects: ["ITO EN (-)"], titleLanguage: .english),
             "an ordinary Bonus panel"),
            ([line("Some Portal", 0.0284, x: 0.288, width: 0.428), line("ITO EN (-) applied.", 0.0645, x: 0.345, width: 0.312)]
                + ordinaryRows, ordinaryBounds, .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .portal, bounds: ordinaryBounds, entries: ordinaryEntries,
                                   effects: ["ITO EN (-)"]),
             "an ordinary portal panel with an effect line"),
            ([line("Some Portal", 0.0284, x: 0.288, width: 0.428)] + rowZero, shortBounds, .english,
             GearDropFrameEvidence(sourceTime: 1, stage: .portal, bounds: shortBounds,
                                   entries: [entry(0, 0, "Power Cube", 5, 4), entry(1, 0, "XMP Burster", 6, 1)]),
             "an ordinary portal panel without an effect line"),
            ([name, bonusTitle("ボーナスアイテム:"), effect, lowItem], b, .english, portalLow,
             "a Japanese Bonus title in an English read"),
        ]
    }()

    @Test("Any other second line, and every ordinary panel, reads as before", arguments: ["swift", "cpp"])
    func unchangedPanels(_ arm: String) throws {
        let logic = try #require(Self.arms.first { $0.0 == arm }).1
        for sample in Self.unchanged {
            let read = logic.textParser(sample.language).read(lines: sample.lines, bounds: sample.bounds, at: 1)
            #expect(read == sample.expected, "\(arm) \(sample.label): \(read)")
            #expect(read.bodyOffset == nil && read.bodyBounds == sample.bounds, "\(arm) \(sample.label)")
        }
    }

    @Test("A second title line is read only above 0.061 from the panel's top, below the title band",
          arguments: [(0.0455, true), (0.0557, true), (0.0609, true), (0.0611, false), (0.0440, false)])
    func secondLinePlace(_ sample: (Double, Bool)) {
        for (arm, logic) in Self.arms {
            let read = logic.textParser(.english).read(
                lines: [Self.name, Self.bonusTitle(at: sample.0), Self.effect, Self.lowItem],
                bounds: Self.oneItemBounds, at: 1)
            #expect((read.stage == .bonus) == sample.1 && (read.bodyOffset != nil) == sample.1,
                    "\(arm) at \(sample.0): \(read.stage)")
        }
    }

    // MARK: - The reader's geometry

    @Test("Row positions and rereads use the body's moved top", arguments: ["swift", "cpp"])
    func readerGeometry(_ arm: String) throws {
        let logic = try #require(Self.arms.first { $0.0 == arm }).1
        let reader = GearDropScreenReader(language: .english, logic: logic)
        for (lines, bounds, positions) in [(Self.oneItem, Self.oneItemBounds, Set([2, 3])),
                                           (Self.fourItems, Self.fourItemsBounds, Set([2, 3, 4, 5])),
                                           (Self.noEffect, Self.noEffectBounds, Set([0, 1]))] {
            let read = logic.textParser(.english).read(lines: lines, bounds: bounds, at: 1)
            let body = try #require(read.bodyBounds)
            let observed = reader.rowPositions(in: lines, bounds: body)
            #expect(observed == positions, "\(arm): \(observed.sorted())")
            for scope in [GearDropScreenReader.RowRereads.unparsed, .lean] {
                #expect(GearDropScreenReader.rereadPositions(observed, entries: read.entries, unreadableRows: 0,
                                                             scope: scope) { _ in false }.isEmpty)
            }
            // Only an empty half of the last row, never the title lines.
            let unresolved = GearDropScreenReader.rereadPositions(observed, entries: read.entries, unreadableRows: 0,
                                                                  scope: .unresolved) { _ in false }
            #expect(unresolved == observed.subtracting(read.entries.map(\.position)).sorted(), "\(arm): \(unresolved)")
            // Every line under the titles lies in a row of the moved body.
            for line in lines.dropFirst(2) where GameText().effect(line.text) == nil {
                #expect(logic.position(line, body) != nil, "\(arm): \(line.text)")
            }
        }
    }

    // MARK: - Which hack the group goes to

    /// A Glyph hack whose result promised bonus items, then its drop as one
    /// such panel; then the next hack and its drop, a portal panel and a Bonus
    /// panel. Frames at 20 Hz, a completed read taken before the frame's
    /// geometry, as in the app; every read is parsed from its lines.
    static func playTwoHacks(_ rig: CxxGearTests.Rig) -> [GearDropSummary] {
        let parser = rig.parser(.english)
        let tracker = rig.tracker()
        let session = rig.session()
        let portalBounds = GearDropPanelBounds(top: top, bottom: top + 0.095)
        let portal = [line("Some Portal", 0.0284, x: 0.288, width: 0.428),
                      line("L8 x1 Resonator", 0.0655, x: 0.131, width: 0.335)]
        let bonus = [line("Bonus items:", 0.0294, x: 0.372, width: 0.257),
                     line("L8 x2 Resonator", 0.0655, x: 0.131, width: 0.335)]
        var reads: [(time: Double, lines: [ResultTextLine], bounds: GearDropPanelBounds)] = []
        reads += (0..<10).map { (106.05 + Double($0) * 0.2, oneItem, oneItemBounds) }
        reads += (0..<5).map { (116.05 + Double($0) * 0.2, portal, portalBounds) }
        reads += (0..<5).map { (117.05 + Double($0) * 0.2, bonus, portalBounds) }
        func shown(_ time: Double) -> Bool { (106.0...108.0).contains(time) || (116.0...118.0).contains(time) }
        var hacks: [(time: Double, hack: Int, bonus: Int)] = [(100, 1, 3), (110, 2, 2)]
        var pending = reads[...]
        var closed: [GearDropSummary] = []
        for step in 0...500 {
            let time = 100 + Double(step) * 0.05
            while let next = hacks.first, next.time <= time {
                session.enqueue(hackID: next.hack, at: next.time)
                session.accept(CxxGearTests.result(hack: next.hack, bonus: next.bonus))
                hacks.removeFirst()
            }
            while let read = pending.first, read.time + 0.05 <= time + 1e-9 {
                let evidence = parser.read(lines: read.lines, bounds: read.bounds, at: read.time)
                if let group = tracker.accept(evidence) { closed.append(session.close(group)) }
                pending = pending.dropFirst()
            }
            let inFlight = pending.first.flatMap { $0.time <= time ? $0.time : nil }
            if let group = tracker.observe(at: time, panelCandidate: shown(time), pendingReadSourceTime: inFlight) {
                closed.append(session.close(group))
            }
        }
        if let group = tracker.finish(at: 126, reason: "endOfStream") { closed.append(session.close(group)) }
        return closed
    }

    @Test("A group of only this panel goes to the waiting Glyph hack, and the next drop to the next hack",
          arguments: ["swift", "cpp"])
    func groupGoesToTheGlyphHack(_ arm: String) throws {
        let groups = Self.playTwoHacks(arm == "swift" ? .swift() : .cxx())
        try #require(groups.count == 2, "\(arm): \(groups)")
        let first = groups[0], second = groups[1]
        #expect(first.hackID == 1 && first.association == .ordered, "\(arm): \(first)")
        #expect(first.panels.map(\.stage) == [.bonus] && first.panels.map(\.partial) == [false], "\(arm): \(first)")
        #expect(first.panels.first?.entries.map { "L\($0.level ?? 0) \($0.item ?? "?") x\($0.quantity)" }
                    == ["L6 XMP Burster x3"])
        #expect(first.panels.first?.effects == ["ITO EN (-)"])
        #expect(second.hackID == 2 && second.association == .ordered, "\(arm): \(second)")
        #expect(second.panels.map(\.stage) == [.portal, .bonus] && second.panels.map(\.partial) == [false, false])
        // The game showed the whole drop: nothing from the portal, the bonus
        // rows read. The export's flag for two panels stays false.
        #expect(first.panels.map(\.bonusTitleUnderName) == [true], "\(arm): \(first)")
        #expect(first.dropReadInFull && !first.bothPanelsRead, "\(arm): \(first)")
        #expect(second.panels.map(\.bonusTitleUnderName) == [false, false], "\(arm): \(second)")
        #expect(second.dropReadInFull && second.bothPanelsRead, "\(arm): \(second)")
    }

    // MARK: - The panel keeps its title

    /// Reads of one panel after another, 0.2 s apart, each with the second
    /// title line's offset or without, then the group's end. A stage other
    /// than portal or Bonus is a read with no panel title.
    static func track(_ rig: CxxGearTests.Rig, _ reads: [(stage: GearDropStage, underName: [Bool])]) -> GearDropSummary? {
        let tracker = rig.tracker()
        var time = 10.0
        for panel in reads {
            for underName in panel.underName {
                tracker.accept(GearDropFrameEvidence(
                    sourceTime: time, stage: panel.stage, bounds: oneItemBounds,
                    entries: [entry(0, 1, "XMP Burster", 6, 3)], effects: ["ITO EN (-)"],
                    titleLanguage: panel.stage == .bonus ? .english : nil, bodyOffset: underName ? 0.027 : nil))
                time += 0.2
            }
        }
        return tracker.finish(at: time, reason: "panelLeft")
    }

    /// Each case: the reads, then each saved panel's stage, partial flag and
    /// marker.
    static let trackedCases: [(reads: [(stage: GearDropStage, underName: [Bool])],
                               panels: [(GearDropStage, Bool, Bool)], label: String)] = [
        ([(.bonus, [true, true, true])], [(.bonus, false, true)], "every read under the name"),
        ([(.bonus, [true, true])], [(.bonus, false, true)], "the two reads that confirm its row"),
        ([(.bonus, [false, false, false])], [(.bonus, false, false)], "an ordinary Bonus panel"),
        ([(.portal, [false, false, false])], [(.portal, false, false)], "a portal panel"),
        ([(.portal, [true, true, true])], [(.portal, false, false)], "a portal read with an offset is no Bonus panel"),
        ([(.portal, [false, false]), (.bonus, [true, true])], [(.portal, false, false), (.bonus, false, true)],
         "a portal panel, then a Bonus panel under the name"),
        ([(.bonus, [true, false, true])], [(.bonus, false, false)], "one read between them without the line"),
        ([(.bonus, [false, true, true])], [(.bonus, false, false)], "the first read without the line"),
        ([(.bonus, [true, true, false])], [(.bonus, false, false)], "the last read without the line"),
        ([(.bonus, [true]), (.unknown, [false]), (.bonus, [true, true])], [(.bonus, false, true)],
         "an unread title between reads under the name"),
        ([(.bonus, [true])], [(.bonus, true, true)], "one read: partial, still under the name"),
    ]

    @Test("A Bonus panel keeps the title under the name only when every read of it showed that title",
          arguments: ["swift", "cpp"])
    func trackerKeepsTheTitle(_ arm: String) throws {
        for sample in Self.trackedCases {
            let summary = try #require(Self.track(arm == "swift" ? .swift() : .cxx(), sample.reads), "\(arm) \(sample.label)")
            let panels = summary.panels.map { "\($0.stage.rawValue) partial \($0.partial) underName \($0.bonusTitleUnderName)" }
            let expected = sample.panels.map { "\($0.0.rawValue) partial \($0.1) underName \($0.2)" }
            #expect(panels == expected, "\(arm) \(sample.label)")
        }
    }

    // MARK: - The drop read in full

    static func panel(_ stage: GearDropStage, partial: Bool = false, underName: Bool = false,
                      item: String? = "XMP Burster") -> GearDropSummary.Panel {
        .init(stage: stage, entries: [GearDropEntry(column: 0, row: 1, item: item, levelState: .known, level: 6,
                                                    quantity: 3)],
              partial: partial, effects: ["ITO EN (-)"], bonusTitleUnderName: underName)
    }

    static func group(_ panels: [GearDropSummary.Panel], hackID: Int? = 1) -> GearDropSummary {
        GearDropSummary(groupID: 1, startedAt: 10, closedAt: 12, closeReason: "panelLeft", hackID: hackID,
                        association: hackID == nil ? .noWaitingHack : .ordered, panels: panels)
    }

    /// Each case: the panels, then `dropReadInFull`, `bothPanelsRead` and
    /// `panelsReadInFull`.
    static let completeness: [(panels: [GearDropSummary.Panel], drop: Bool, both: Bool, observed: Bool, label: String)] = [
        ([panel(.portal), panel(.bonus)], true, true, true, "portal and Bonus panels read in full"),
        ([panel(.portal, partial: true), panel(.bonus)], false, false, false, "portal and Bonus, the portal partial"),
        ([panel(.portal), panel(.bonus, partial: true)], false, false, false, "portal and Bonus, the Bonus partial"),
        ([panel(.bonus, underName: true)], true, false, true, "only the panel under the name, read in full"),
        ([panel(.bonus, partial: true, underName: true)], false, false, false, "only the panel under the name, partial"),
        ([panel(.bonus)], false, false, true, "only an ordinary Bonus panel: its portal panel was missed"),
        ([panel(.portal)], false, false, true, "only a portal panel"),
        ([panel(.portal), panel(.bonus, item: nil)], false, true, false, "portal and Bonus with an unidentified row"),
        ([panel(.bonus, underName: true, item: nil)], false, false, false, "under the name with an unidentified row"),
        ([panel(.portal), panel(.bonus, underName: true)], true, true, true, "portal, then a Bonus panel under the name"),
        ([panel(.bonus, underName: true), panel(.bonus)], false, false, true, "under the name, then another Bonus panel"),
        ([panel(.portal, underName: true)], false, false, true, "a portal panel marked under the name"),
        ([], false, false, false, "no panel"),
    ]

    @Test("The drop is read in full with both panels, or with only the panel under the name")
    func dropReadInFull() {
        for sample in Self.completeness {
            let summary = Self.group(sample.panels)
            #expect(summary.dropReadInFull == sample.drop, "\(sample.label)")
            #expect(summary.bothPanelsRead == sample.both, "\(sample.label)")
            #expect(summary.panelsReadInFull == sample.observed, "\(sample.label)")
        }
    }

    @Test("The floating window reads the panel under the name as read, and an ordinary lone Bonus panel as partial",
          arguments: ["swift", "cpp"])
    func floatingWindow(_ arm: String) {
        func tracker(standalone: Bool = false) -> any GearDropDisplaying {
            arm == "swift" ? GearDropDisplayTracker(standalone: standalone) : CxxGearDropDisplayTracker(standalone: standalone)
        }
        for sample in Self.completeness {
            var display = tracker()
            display.finished(Self.group(sample.panels))
            display.update(waiting: [], reading: false, associationUncertain: false, at: 12)
            #expect(display.display?.state == (sample.drop ? .read : .partial), "\(arm) \(sample.label)")
        }
        // Unattached stays unattached, and gear-only capture asks only that
        // every panel shown was read in full.
        var unattached = tracker()
        unattached.finished(Self.group([Self.panel(.bonus, underName: true)], hackID: nil))
        unattached.update(waiting: [], reading: false, associationUncertain: false, at: 12)
        #expect(unattached.display?.state == .unattached, "\(arm)")
        var standalone = tracker(standalone: true)
        standalone.finished(Self.group([Self.panel(.bonus)], hackID: nil))
        standalone.update(waiting: [], reading: false, associationUncertain: false, at: 12)
        #expect(standalone.display?.state == .read, "\(arm)")
    }

    // MARK: - Saved readings

    @Test("A panel saved before the marker reads false; the marker is written only when true")
    func panelCoding() throws {
        // As every earlier build wrote a panel.
        let older = Data(#"{"stage":"bonus","entries":[{"column":0,"row":1,"item":"XMP Burster","levelState":"known","level":6,"quantity":3}],"partial":false,"effects":["ITO EN (-)"]}"#.utf8)
        let decoded = try JSONDecoder().decode(GearDropSummary.Panel.self, from: older)
        #expect(!decoded.bonusTitleUnderName && decoded == Self.panel(.bonus))
        let bare = try JSONDecoder().decode(GearDropSummary.Panel.self,
                                            from: Data(#"{"stage":"portal","entries":[],"partial":true}"#.utf8))
        #expect(bare == GearDropSummary.Panel(stage: .portal, entries: [], partial: true))
        for panel in [Self.panel(.bonus), Self.panel(.bonus, underName: true), Self.panel(.portal, partial: true),
                      GearDropSummary.Panel(stage: .portal, entries: [], partial: true)] {
            let data = try JSONEncoder().encode(panel)
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect((object["bonusTitleUnderName"] as? Bool) == (panel.bonusTitleUnderName ? true : nil))
            let others: Set<String> = panel.effects == nil ? ["stage", "entries", "partial"]
                : ["stage", "entries", "partial", "effects"]
            #expect(Set(object.keys).subtracting(["bonusTitleUnderName"]) == others)
            #expect(try JSONDecoder().decode(GearDropSummary.Panel.self, from: data) == panel)
        }
    }
}
