import CoreGraphics
import CoreText
import Foundation
import Testing
import GlyphRecognition
@testable import GlyphRecognitionImages

/// Without retries (constrained), the one title-recovery family first reads
/// the panel crop at 2x, as it always did; only when that pass finds no
/// single title line at 0.7 or more does one more pass in the same family read
/// the title zone with a 0.03 margin (still 2x). With retries every family
/// reads the panel crop only, as before. On a Mac, the panel crop read the CJK-only
/// portal name of a field session's hack 1 on 9 of 40 frames, the title-zone
/// crop on 40 of 40 (`zone0.03`).
///
/// Serialized, and every Vision read runs on a thread of its own (`offPool`):
/// a synchronous Vision call blocks its thread for the whole request, and
/// enough of those on Swift's shared pool deadlock the Mac test run. Drawn
/// CJK names are scripted (`cjkTitle`): Vision's score for them
/// differs by machine.
@Suite("Constrained gear title pass with a title-zone fallback", .serialized, .timeLimit(.minutes(5)))
struct GearTitlePassScaleTests {
    /// Hands a CGImage to the reading thread.
    struct Frame: @unchecked Sendable { let image: CGImage }

    /// Runs synchronous Vision work on a thread of its own and awaits it, so
    /// no pool thread waits on Vision. Expectations stay in the test body.
    func offPool<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Thread { continuation.resume(with: Result { try body() }) }.start()
        }
    }

    func fixture(_ path: String) throws -> CGImage {
        let data = try Data(contentsOf: ReferenceData.fixturesDirectory.appendingPathComponent("\(path).png"))
        return try #require(ImageDecoder.cgImage(from: data))
    }

    /// `four-base` with its title painted over in the panel's colour and
    /// owned text drawn in its place.
    func replacingTitle(in image: CGImage, with title: String) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(CGColor(red: 0.06, green: 0.06, blue: 0.12, alpha: 1))
        context.fill(CGRect(x: 20, y: 399, width: 522, height: 44))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String):
                CTFontCreateWithName("PingFangTC-Regular" as CFString, 18, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(red: 0.75, green: 0.70, blue: 0.95, alpha: 1)
        ]))
        context.textPosition = CGPoint(x: (562 - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: 433)
        CTLineDraw(line, context)
        return try #require(context.makeImage())
    }

    static func english() -> GameLanguageMemory { GameLanguageMemory(language: .english, isAutomatic: false) }

    static func describe(_ passes: [GearReadPass]) -> String {
        passes.map { "\($0.purpose.rawValue) \($0.languages.joined(separator: "+")): \($0.lines) lines, "
            + "\($0.titleLines) title \($0.titleConfidences)" }.joined(separator: "; ")
    }

    static func items(_ evidence: GearDropFrameEvidence) -> [String] {
        evidence.entries.map { "\($0.level.map { "L\($0) " } ?? "")\($0.item ?? "?") x\($0.quantity)" }
    }

    // MARK: - (a) The fallback decision and its crop, without Vision

    static let decisionBounds = GearDropPanelBounds(top: 0.286, bottom: 0.383)
    static func line(_ confidence: Double, y: Double = 0.306) -> ResultTextLine {
        ResultTextLine(text: "Reference", confidence: confidence, x: 0.29, y: y, width: 0.42, height: 0.024)
    }

    @Test("A panel-crop title pass gets the title-zone fallback unless it found one title line at 0.7 or more")
    func fallbackDecision() {
        let bounds = Self.decisionBounds
        #expect(!GearDropScreenReader.needsTitleFallback([Self.line(1)], bounds: bounds))
        #expect(!GearDropScreenReader.needsTitleFallback([Self.line(0.7)], bounds: bounds))
        // A row line below the title zone doesn't count either way.
        #expect(!GearDropScreenReader.needsTitleFallback([Self.line(1), Self.line(0.3, y: 0.34)], bounds: bounds))
        #expect(GearDropScreenReader.needsTitleFallback([], bounds: bounds))
        #expect(GearDropScreenReader.needsTitleFallback([Self.line(0.5)], bounds: bounds))
        #expect(GearDropScreenReader.needsTitleFallback([Self.line(1), Self.line(1)], bounds: bounds))
        #expect(GearDropScreenReader.needsTitleFallback([Self.line(1, y: 0.34)], bounds: bounds))
    }

    @Test("The fallback crops the title zone with a 0.03 margin across the panel crop's width, in whole pixels")
    func fallbackRect() {
        let panel = CGRect(x: 20, y: 300, width: 523, height: 400)
        // 0.27 ... 0.375 of the height.
        #expect(GearDropScreenReader.titleZoneRect(panel, bounds: GearDropPanelBounds(top: 0.3, bottom: 0.7), imageHeight: 1000)
            == CGRect(x: 20, y: 270, width: 523, height: 105))
        // Not above the frame.
        #expect(GearDropScreenReader.titleZoneRect(panel, bounds: GearDropPanelBounds(top: 0.01, bottom: 0.5), imageHeight: 1000)
            == CGRect(x: 20, y: 0, width: 523, height: 85))
        // Not below the panel.
        #expect(GearDropScreenReader.titleZoneRect(panel, bounds: GearDropPanelBounds(top: 0.3, bottom: 0.35), imageHeight: 1000)
            == CGRect(x: 20, y: 270, width: 523, height: 80))
        let odd = GearDropScreenReader.titleZoneRect(panel, bounds: GearDropPanelBounds(top: 0.3333, bottom: 0.7), imageHeight: 1217)
        #expect(odd == odd.integral)
        #expect(odd.minY <= (0.3333 - 0.03) * 1217 && odd.maxY >= (0.3333 + 0.075) * 1217)
    }

    // MARK: - (b) CJK portal titles, constrained and unconstrained

    /// Owned CJK-only names; the English item pass doesn't read them.
    static let cjkTitles = ["測試傳送", "參考地標", "測試用傳送門", "测试传送门"]

    @Test("A CJK-only portal name is read, constrained (one family, one pass) and unconstrained (one title-zone pass per family)",
          arguments: cjkTitles, [false, true])
    func cjkTitle(_ title: String, retries: Bool) throws {
        // Scripted (`GearScriptedTitleRead`): which family reads
        // a drawn name at 0.7 or more is up to the machine's Vision. Title
        // recovery now reads `titleZoneRect` directly (at most one pass per
        // family), and accepts an unconfident non-reserved title when the body
        // already parses as a drop panel.
        typealias Scripted = GearScriptedTitleRead
        let families = GearDropScreenReader.titleFamilies
        let expected = GearDropTextParser().read(lines: [Scripted.title("Reference", 1)] + Scripted.rows,
                                                 bounds: Scripted.bounds, at: 0)
        try #require(expected.stage == .portal && !expected.entries.isEmpty)
        typealias Script = (Scripted.Crop, [String]) -> [ResultTextLine]
        let scripts: [(String, Script, [Scripted.Pass])]
        if retries {
            scripts = [
                ("the first family reads it at 1.0 on the title zone",
                 { _, languages in [Scripted.title(title, languages == families[0] ? 1 : 0.5)] },
                 [.init(crop: .zone, languages: families[0])]),
                ("the first family at 0.5, the second reads it at 1.0",
                 { _, languages in [Scripted.title(title, languages == families[1] ? 1 : 0.5)] },
                 [.init(crop: .zone, languages: families[0]), .init(crop: .zone, languages: families[1])]),
                ("every family scores 0.5, body-backed fallback accepts it after checking all families",
                 { _, _ in [Scripted.title(title, 0.5)] },
                 families.map { .init(crop: .zone, languages: $0) }),
            ]
        } else {
            scripts = [
                ("the title zone reads it at 1.0",
                 { _, languages in [Scripted.title(title, languages == families[0] ? 1 : 0.5)] },
                 [.init(crop: .zone, languages: families[0])]),
                ("the title zone scores 0.5, body-backed fallback accepts it",
                 { _, _ in [Scripted.title(title, 0.5)] },
                 [.init(crop: .zone, languages: families[0])]),
            ]
        }
        for (label, script, passes) in scripts {
            let reading = try Scripted.read(panel: Scripted.rows, retries: retries, script: script)
            #expect(reading.evidence.stage == .portal, "\(label): \(reading.titlePasses)")
            #expect(reading.evidence.entries == expected.entries, "\(label)")
            #expect(reading.evidence.unreadableRows == 0, "\(label)")
            #expect(!reading.untitledPanel, "\(label)")
            let titlePasses = reading.titlePasses
            #expect(!titlePasses.isEmpty, "the title pass read it: \(label)")
            #expect(titlePasses.allSatisfy { $0.crop == .zone }, "title-zone crop: \(label): \(titlePasses)")
            #expect(titlePasses == passes, "\(label): \(titlePasses)")
        }
    }

    @Test("A painted-out title takes one title-zone pass without retries and one per family with retries")
    func fallbackOnlyConstrained() async throws {
        let frame = Frame(image: try replacingTitle(in: fixture("Gear/four-base"), with: ""))
        let bounds = try #require(try GearDropScreenReader().bounds(in: frame.image))
        for retries in [false, true] {
            let reading = try await offPool {
                try GearDropScreenReader.reading(frame.image, bounds: bounds, sourceTime: 1,
                    titleMemory: GearTitleLanguageMemory(), languages: Self.english(), retries: retries,
                    rereadsUnreadableRows: true)
            }
            #expect(reading.evidence.stage == .unknown && reading.evidence.entries.isEmpty)
            #expect(reading.untitledPanel, "\(Self.describe(reading.passes))")
            let families = reading.passes.filter { $0.purpose == .title }.map(\.languages)
            if retries {
                #expect(families == GearDropScreenReader.titleFamilies, "\(Self.describe(reading.passes))")
            } else {
                #expect(families == [GearDropScreenReader.titleFamilies[0]], "\(Self.describe(reading.passes))")
            }
        }
    }

    // MARK: - CJK portal title at 0.5: logged values & drawn synthetic panels

    @Test("Logged values (en empty, zh/ja 0.5, ko 0.3 with drop body) read as a portal panel; reserved titles veto")
    func loggedReportValues() throws {
        // Logged bounds and pass confidences from a field report;
        // invented title only.
        let bounds = GearDropPanelBounds(top: 0.314735, bottom: 0.482117)
        let syntheticTitle = "测试牌坊"
        let titleLine = { (text: String, confidence: Double) in
            ResultTextLine(text: text, confidence: confidence, x: 0.41, y: 0.332, width: 0.18, height: 0.020)
        }
        let body: [ResultTextLine] = [
            ResultTextLine(text: "ITO EN (-) applied.", confidence: 1, x: 0.34, y: 0.368, width: 0.32, height: 0.022),
            ResultTextLine(text: "L8 x1 Ultra Strike", confidence: 1, x: 0.13, y: 0.408, width: 0.33, height: 0.018),
            ResultTextLine(text: "L8 x2 XMP Burster", confidence: 1, x: 0.52, y: 0.408, width: 0.38, height: 0.018),
            ResultTextLine(text: "L8 x1 Resonator", confidence: 1, x: 0.13, y: 0.445, width: 0.35, height: 0.015),
        ]
        let passes: [[ResultTextLine]] = [
            [],                                 // Pass 1: en-US+zh-Hans (0 title lines)
            [titleLine(syntheticTitle, 0.5)],   // Pass 2: zh-Hant+zh-Hans+en-US (0.5)
            [titleLine(syntheticTitle, 0.5)],   // Pass 3: ja-JP+en-US (0.5)
            [titleLine(syntheticTitle, 0.3)],   // Pass 4: ko-KR+en-US (0.3)
        ]
        let chosen = try #require(GearDropScreenReader.unconfidentTitleFallback(in: passes, text: GameText(.english)))
        #expect(chosen.confidence == 0.5)
        let parsed = GearDropTextParser(language: .english).read(lines: [chosen] + body, bounds: bounds, at: 150993.982)
        #expect(parsed.stage == .portal)
        #expect(parsed.effects == ["ITO EN (-)"])
        #expect(parsed.entries.count == 3 && parsed.unreadableRows == 0)
        #expect(!GearDropScreenReader.needsOtherLanguages(parsed), "no 4-language sweep once portal rows are complete")

        // Reserved titles in any pass veto the fallback, even at 0.3 or 0.5.
        for reserved in ["Bonus items:", "Bonvs items:", "Bounty Claimed", "Bounty Clalmed",
                         "奖励物品:", "獎勵物品:", "ボーナスアイテム:", "보너스 아이템:",
                         "已申领小目标", "已申領小目標", "依頼完了", "현상금 완료",
                         "Portal running hot. Cooldown in 12s"] {
            let vetoed: [[ResultTextLine]] = [[], [titleLine("FO些", 0.3)], [titleLine(reserved, 0.5)]]
            #expect(GearDropScreenReader.unconfidentTitleFallback(in: vetoed, text: GameText(.english)) == nil,
                    "reserved title must veto: \(reserved)")
        }
        // Without a drop body, the 0.5 title still stays unknown (0.7 floor intact).
        let noBody = GearDropTextParser(language: .english).read(lines: [chosen], bounds: bounds, at: 1)
        #expect(noBody.stage == .unknown && noBody.entries.isEmpty)
    }

    @Test("Synthetic drawn panels with CJK-only titles that Vision scores at 0.5 read as portal panels without a language sweep",
          arguments: ["测试牌坊", "虚拟雕塑", "实验钟楼"])
    func syntheticHalfConfidenceCjkTitle(_ title: String) async throws {
        // Vision scores these drawn synthetic CJK-only titles <= 0.5 on both
        // panel and title-zone crops across all families (the exact failure
        // mode). Automatic English must read the portal panel
        // without sweeping all four other game languages (<= 4 passes vs 12).
        let base = try fixture("Gear/four-base")
        let frame = Frame(image: try replacingTitle(in: base, with: title))
        let bounds = try #require(try GearDropScreenReader().bounds(in: frame.image))
        let autoEnglish = GameLanguageMemory(language: .english, isAutomatic: true)
        let reading = try await offPool {
            try GearDropScreenReader.reading(frame.image, bounds: bounds, sourceTime: 1,
                titleMemory: GearTitleLanguageMemory(), languages: autoEnglish, retries: true,
                rereadsUnreadableRows: true, lean: true)
        }
        #expect(reading.evidence.stage == .portal, "\(title): \(Self.describe(reading.passes))")
        #expect(reading.evidence.entries.count == 2 && reading.evidence.entries.reduce(0) { $0 + $1.quantity } == 3,
                "\(title): \(Self.items(reading.evidence))")
        #expect(reading.evidence.unreadableRows == 0 && !reading.untitledPanel)
        #expect(reading.passes.count <= 4, "no other-language sweep: \(Self.describe(reading.passes))")
    }

    @Test("A drawn localized Bonus or Bounty title never becomes a portal panel under the fallback",
          arguments: ["獎勵物品:", "奖励物品:", "ボーナスアイテム:", "보너스 아이템:",
                      "Bounty Claimed", "已申领小目标", "依頼完了", "현상금 완료"])
    func drawnReservedTitlesRejected(_ title: String) async throws {
        let frame = Frame(image: try replacingTitle(in: fixture("Gear/four-base"), with: title))
        let bounds = try #require(try GearDropScreenReader().bounds(in: frame.image))
        let reading = try await offPool {
            try GearDropScreenReader.reading(frame.image, bounds: bounds, sourceTime: 1,
                titleMemory: GearTitleLanguageMemory(), languages: Self.english(), retries: true,
                rereadsUnreadableRows: true, lean: true)
        }
        #expect(reading.evidence.stage != .portal && reading.evidence.stage != .bonus,
                "\(title) -> \(reading.evidence.stage): \(Self.describe(reading.passes))")
        #expect(reading.evidence.entries.isEmpty)
    }

    @Test("A painted-out blank title in automatic mode deduplicates title passes across the language sweep")
    func blankTitleAutoModeDeduplicatesPasses() async throws {
        let frame = Frame(image: try replacingTitle(in: fixture("Gear/four-base"), with: ""))
        let bounds = try #require(try GearDropScreenReader().bounds(in: frame.image))
        let reading = try await offPool {
            try GearDropScreenReader.reading(frame.image, bounds: bounds, sourceTime: 1,
                titleMemory: GearTitleLanguageMemory(),
                languages: GameLanguageMemory(language: .english, isAutomatic: true), retries: true,
                rereadsUnreadableRows: true, lean: true)
        }
        #expect(reading.evidence.stage == .unknown && reading.evidence.entries.isEmpty && reading.untitledPanel)
        // 1 en panel + 3 CJK title passes + 4 other-language panel passes + at
        // most 1 en-US title pass = 9 max (was 24 without per-frame title caching).
        #expect(reading.passes.count <= 9, "\(Self.describe(reading.passes))")
    }

    // MARK: - (c) Recorded panels read as their own tests expect, retries on and off

    struct Expected: Sendable, CustomTestStringConvertible {
        let path: String
        let language: GameLanguage
        let stage: GearDropStage
        /// The rows as `items`, when the fixture's test names them.
        let items: [String]?
        let count: Int
        let quantity: Int
        var testDescription: String { path }
    }

    /// Copied from `GearDropScreenReaderTests` ("Sanitized recorded
    /// panels…", "An English portal heading…") and `GameLanguageImageTests`
    /// ("A Chinese Bonus panel…", "A Japanese panel…").
    static let recorded: [Expected] = [
        Expected(path: "Gear/four-base", language: .english, stage: .portal, items: nil, count: 2, quantity: 3),
        Expected(path: "Gear/four-bonus", language: .english, stage: .bonus, items: nil, count: 5, quantity: 13),
        Expected(path: "Gear/five-base", language: .english, stage: .portal, items: nil, count: 2, quantity: 2),
        Expected(path: "Gear/five-bonus", language: .english, stage: .bonus, items: nil, count: 3, quantity: 3),
        Expected(path: "Gear/multiplied-base", language: .english, stage: .portal, items: nil, count: 1, quantity: 2),
        Expected(path: "Gear/multiplied-bonus", language: .english, stage: .bonus, items: nil, count: 5, quantity: 24),
        Expected(path: "Gear/latin-title-chinese", language: .simplifiedChinese, stage: .portal,
                 items: ["L6 XMP Burster x1", "L6 Resonator x1"], count: 2, quantity: 2),
        Expected(path: "Languages/zh-bonus", language: .simplifiedChinese, stage: .bonus,
                 items: ["L6 XMP Burster x4", "L5 XMP Burster x1", "L6 Resonator x5"], count: 3, quantity: 10),
        Expected(path: "Languages/ja-portal-cut", language: .japanese, stage: .portal,
                 items: ["Aegis Shield x1", "Portal Shield x1", "L6 XMP Burster x1", "L5 XMP Burster x2",
                         "L5 Resonator x1"], count: 5, quantity: 6)
    ]

    @Test("Recorded English, Chinese and Japanese panels read as their own tests expect, retries on and off",
          arguments: recorded, [true, false])
    func recordedPanels(_ sample: Expected, retries: Bool) async throws {
        let frame = Frame(image: try fixture(sample.path))
        let bounds = try #require(try GearDropScreenReader().bounds(in: frame.image))
        let reading = try await offPool {
            try GearDropScreenReader.reading(frame.image, bounds: bounds, sourceTime: 1,
                titleMemory: GearTitleLanguageMemory(),
                languages: GameLanguageMemory(language: sample.language, isAutomatic: false), retries: retries,
                rereadsUnreadableRows: true)
        }
        let evidence = reading.evidence
        #expect(evidence.stage == sample.stage, "\(Self.describe(reading.passes))")
        if let items = sample.items {
            #expect(Self.items(evidence) == items)
        }
        #expect(evidence.entries.count == sample.count, "\(Self.items(evidence))")
        #expect(evidence.entries.reduce(0) { $0 + $1.quantity } == sample.quantity, "\(Self.items(evidence))")
        #expect(evidence.unreadableRows == 0)
        #expect(!reading.untitledPanel)
    }
}
