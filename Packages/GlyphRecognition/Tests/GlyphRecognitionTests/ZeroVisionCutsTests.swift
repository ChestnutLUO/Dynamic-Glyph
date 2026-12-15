import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import GlyphRecognition
@testable import GlyphRecognitionImages

@Suite("Zero-Vision cuts (hardened)", .serialized)
struct ZeroVisionCutsTests {
    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = 0
        func increment() { lock.withLock { storage += 1 } }
        var value: Int { lock.withLock { storage } }
    }

    private func fixture(_ path: String) throws -> CGImage {
        let url = try ReferenceData.fixturesDirectory.appendingPathComponent(path)
        return try #require(ImageDecoder.cgImage(from: try Data(contentsOf: url)))
    }

    @Test("Both cuts are off by default")
    func cutsOffByDefault() {
        if #available(macOS 15.0, iOS 18.0, *) {
            let header = HeaderTextRecognizer(language: .english)
            #expect(!header.skipsAbsentHeaders && header.templateCache == nil)
        }
        let commands = CommandNoticeCapture()
        #expect(!commands.usesSignatureCache)
    }

    @Test("Header visual cache skips only truly empty crops, sends irregular crops to Vision, and requires two reads + spot-checks")
    func headerVisualCacheHardened() async throws {
        guard #available(macOS 15.0, iOS 18.0, *) else { return }
        let trulyEmpty = [
            "Results/three-final.png",
            "Gear/four-base.png",
            "PortalLevel/portal-l8.png",
            "PortalLevel/map-drop.png",
        ]
        // Spot-check every 3 hits so we can exercise verification and eviction directly.
        let cache = HeaderTemplateCache(spotCheckEveryHits: 3, spotCheckInterval: 30.0)
        let recognizer = HeaderTextRecognizer(language: .english, templateCache: cache, skipsAbsentHeaders: true)

        let visionCalls = AtomicCounter()
        TextReadProbe.setObserver { kind, _ in
            if kind == .headerFast || kind == .headerAccurate { visionCalls.increment() }
        }
        defer { TextReadProbe.setObserver(nil) }

        // 1. Truly blank/dark header crops skip Vision via the empty-crop gate.
        for path in trulyEmpty {
            let reading = try await recognizer.read(fixture(path), sourceTime: 1)
            #expect(reading.phase == .unknown)
        }
        #expect(visionCalls.value == 0)
        #expect(cache.gateSkips == trulyEmpty.count)

        // 1b. Bright notification banner is `.irregular`, NOT `.empty` -> must run Vision.
        let bannerReading = try await recognizer.read(fixture("Banner/banner-00554.png"), sourceTime: 1.5)
        #expect(bannerReading.phase == .unknown)
        #expect(visionCalls.value == 1)
        #expect(cache.gateSkips == trulyEmpty.count)

        // 2. Two distinct Vision reads required before promoting a phrase to confirmed.
        let pres1 = try fixture("Phases/field-00443.png")
        let pres2 = try fixture("Phases/field-00456.png")
        let pres3 = try fixture("Phases/field-00472.png")
        let r1 = try await recognizer.read(pres1, sourceTime: 2.0)
        #expect(r1.phase == .presenting && visionCalls.value == 2)
        // Still pending after 1 read -> 2nd distinct frame must still run Vision.
        let r2 = try await recognizer.read(pres2, sourceTime: 2.1)
        #expect(r2.phase == .presenting && visionCalls.value == 3)

        // 3. Now confirmed: next 3 hits resolve with zero Vision calls.
        for i in 0..<3 {
            let t = 2.2 + Double(i) * 0.1
            let r = try await recognizer.read(pres3, sourceTime: t)
            #expect(r.phase == .presenting && r.sourceTime == t)
        }
        #expect(visionCalls.value == 3)
        #expect(cache.hits == 3)

        // 4. 4th lookup hits `spotCheckEveryHits == 3` -> runs 1 real Vision check to verify.
        let spot = try await recognizer.read(pres3, sourceTime: 2.6)
        #expect(spot.phase == .presenting)
        #expect(visionCalls.value == 4)
        #expect(cache.spotChecks == 1)

        // 5. A disagreeing verification reading immediately evicts the confirmed entry.
        let crop = try #require(recognizer.headerCrop(of: pres3))
        let decoded = try ImageDecoder.decodeColor(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        let sig = try #require(HeaderVisualSignature.extract(rgb: decoded.pixels, width: decoded.width,
                                                             rows: 0..<decoded.height, frameHeight: pres3.height))
        cache.learn(sig, reading: HeaderReading(phase: .command, matchedText: "command channel open",
                                                confidence: 1, sourceTime: 2.7), language: .english)
        #expect(cache.evictions == 1)
        #expect(cache.lookup(sig, language: .english, sourceTime: 2.8) == nil)
    }

    @Test("A real header with a bright edge object beside it returns irregular and still reads via Vision")
    func irregularHeaderNeverSkipsVision() async throws {
        guard #available(macOS 15.0, iOS 18.0, *) else { return }
        let base = try fixture("Phases/field-00443.png")
        let ctx = try #require(CGContext(data: nil, width: base.width, height: base.height,
                                         bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        // Paint bright edge-tab / AssistiveTouch artifacts on both outer edges in the header band
        // so widthFraction exceeds 0.96 -> forces `.irregular`.
        ctx.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
        let headerYFromBottom = Double(base.height) * (1.0 - 0.10)
        ctx.fill(CGRect(x: 12, y: headerYFromBottom, width: 16, height: 30))
        ctx.fill(CGRect(x: Double(base.width) - 28, y: headerYFromBottom, width: 16, height: 30))
        let cluttered = try #require(ctx.makeImage())

        let cache = HeaderTemplateCache()
        let recognizer = HeaderTextRecognizer(language: .english, templateCache: cache, skipsAbsentHeaders: true)
        let crop = try #require(recognizer.headerCrop(of: cluttered))
        let decoded = try ImageDecoder.decodeColor(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        let extraction = HeaderVisualSignature.inspect(rgb: decoded.pixels, width: decoded.width,
                                                       rows: 0..<decoded.height, frameHeight: cluttered.height)
        #expect(extraction == .irregular)

        let visionCalls = AtomicCounter()
        TextReadProbe.setObserver { kind, _ in
            if kind == .headerFast || kind == .headerAccurate { visionCalls.increment() }
        }
        defer { TextReadProbe.setObserver(nil) }

        let reading = try await recognizer.read(cluttered, sourceTime: 4.0)
        #expect(reading.phase == .presenting)
        #expect(visionCalls.value == 1)
        #expect(cache.gateSkips == 0)
    }

    @Test("All header phrases across all five languages and two screen widths have zero cross-phase collisions")
    func fiveLanguageHeaderMatrix() throws {
        let langs: [(String, String, [(String, Bool)])] = [
            ("en", "Helvetica-Bold",
             [("COMMAND CHANNEL OPEN", false), ("INCOMING GLYPH SEQUENCE", false),
              ("GO!", true), ("GLYPH HACK COMPLETE", false)]),
            ("zh-Hans", "PingFangSC-Semibold",
             [("命令频道已打开", false), ("正在接收符文序列", false), ("开始", true), ("符文入侵完成", false)]),
            ("zh-Hant", "PingFangTC-Semibold",
             [("指令頻道已開啟", false), ("正在接收 GLYPH 序列", false), ("符文入侵完成", false)]),
            ("ja", "HiraginoSans-W6",
             [("コマンドチャンネルオープン", false), ("グリフを受信中", false), ("ハック完了", false)]),
            ("ko", "AppleSDGothicNeo-Bold",
             [("명령 채널 열림", false), ("글리프 시퀀스 수신 중", false), ("해킹 완료", false)]),
        ]
        func renderHeader(_ text: String, fontName: String, gold: Bool, fw: Int, fh: Int) throws -> HeaderVisualSignature {
            let ch = Int((0.044 * Double(fh)).rounded(.up))
            let ctx = try #require(CGContext(data: nil, width: fw, height: ch, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.setFillColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: fw, height: ch))
            let font = CTFontCreateWithName(fontName as CFString, Double(fh) * 0.026, nil)
            let color = gold ? CGColor(red: 0.95, green: 0.78, blue: 0.35, alpha: 1)
                             : CGColor(red: 0.92, green: 0.92, blue: 0.94, alpha: 1)
            let attr = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textPosition = CGPoint(x: (Double(fw) - Double(bounds.width)) * 0.5 - Double(bounds.minX),
                                       y: (Double(ch) - Double(bounds.height)) * 0.5 - Double(bounds.minY))
            CTLineDraw(line, ctx)
            let img = try #require(ctx.makeImage())
            let decoded = try ImageDecoder.decodeColor(img, in: CGRect(x: 0, y: 0, width: fw, height: ch))
            return try #require(HeaderVisualSignature.extract(rgb: decoded.pixels, width: fw,
                                                              rows: 0..<ch, frameHeight: fh))
        }
        for (fw, fh) in [(562, 1218), (603, 1311)] {
            for (code, fontName, phrases) in langs {
                let sigs = try phrases.map { (text: $0.0, sig: try renderHeader($0.0, fontName: fontName, gold: $0.1, fw: fw, fh: fh)) }
                for i in 0..<sigs.count {
                    for j in (i + 1)..<sigs.count {
                        let matched = sigs[i].sig.matches(sigs[j].sig, minimumIoU: 0.78)
                        let score = sigs[i].sig.iou(with: sigs[j].sig)
                        #expect(!matched,
                                "\(code) \(fw)x\(fh) HEADER COLLISION '\(sigs[i].text)' vs '\(sigs[j].text)' IoU=\(score)")
                    }
                }
            }
        }
    }

    @Test("Command notice cache requires two Vision reads to learn, two matching frames to confirm, and flushes one-frame notices")
    func commandNoticeCacheHardened() throws {
        try ReferenceData.requireScreenshots()
        func band(_ name: String) throws -> CGImage {
            let url = try #require(Bundle.module.url(forResource: name, withExtension: "png",
                                                     subdirectory: "Fixtures/Commands"))
            return try #require(ImageDecoder.cgImage(from: Data(contentsOf: url)))
        }

        let capture = CommandNoticeCapture(usesSignatureCache: true)
        let complex = try band("complex")
        let noKey = try band("no-key")
        let empty = try band("empty")

        // Hack 1: two distinct frames of COMPLEX HACK read by Vision promote it to cache.
        try capture.observe(band: complex, at: 1.00)
        try capture.observe(band: complex, at: 1.05)
        let f1 = try #require(capture.take(at: 1.05))
        let f2 = try #require(capture.take(at: 1.05))
        capture.accept(try CommandNoticeReader().read(f1), frame: f1)
        // Still only 1 confirmed read -> not promoted yet.
        capture.accept(try CommandNoticeReader().read(f2), frame: f2)
        capture.bind(hackID: 1)
        #expect(capture.summary(hackID: 1).presentation.effective == .complex)

        // Hack 2: two settled frames of COMPLEX HACK confirm via cache with 0 Vision frames queued.
        try capture.observe(band: complex, at: 10.00)
        // After 1st matching frame, not yet confirmed and nothing queued yet.
        #expect(capture.queue.isEmpty && capture.noticeReuses == 0)
        try capture.observe(band: complex, at: 10.05)
        #expect(capture.queue.isEmpty && capture.noticeReuses == 1)
        capture.bind(hackID: 2)
        #expect(capture.summary(hackID: 2).presentation.effective == .complex)

        // Hack 3: one-frame flash followed by empty band flushes saved crop to Vision (never lost, never 1-frame confirmed).
        try capture.observe(band: complex, at: 20.00)
        #expect(capture.queue.isEmpty)
        try capture.observe(band: empty, at: 20.05)
        let flushed = try #require(capture.take(at: 20.05))
        capture.accept(try CommandNoticeReader().read(flushed), frame: flushed)
        capture.bind(hackID: 3)
        #expect(capture.summary(hackID: 3).presentation.effective == .complex)

        // Different notice ("no-key") never hits the COMPLEX cache.
        try capture.observe(band: noKey, at: 30.00)
        #expect(capture.queue.count == 1)
        #expect(capture.queue.first?.signature == nil, "CommandNoticeFrame.signature stays nil for notice frames")
        #expect(capture.queuedSignatureCount == 1)
        // Expiring a frame in take(at:) drains its private stashed signature.
        #expect(capture.take(at: 32.00) == nil)
        #expect(capture.queuedSignatureCount == 0)

        // When the switch is off, nothing is stashed in the private signature table.
        let off = CommandNoticeCapture(usesSignatureCache: false)
        try off.observe(band: complex, at: 1.00)
        #expect(off.queue.count == 1 && off.queue.first?.signature == nil)
        #expect(off.queuedSignatureCount == 0)
        off.cancel()
        #expect(off.queuedSignatureCount == 0)
    }

    @Test("All six command notices across all five languages and two screen widths have zero 4-quadrant collisions")
    func fiveLanguageCommandNoticeMatrix() throws {
        // Real notice strings per language from GameText.swift.
        let languageNotices: [(String, [String])] = [
            ("en", ["SIMPLE HACK", "COMPLEX HACK", "REQUEST KEY", "NO KEY", "ONLY KEY", "INVALID COMMAND"]),
            ("zh-Hans", ["简单入侵", "复杂入侵", "请求钥匙", "没有钥匙", "只有钥匙", "指令无效"]),
            ("zh-Hant", ["簡單入侵", "複雜入侵", "請求鑰匙", "沒有鑰匙", "僅獲取鑰匙", "指令無效"]),
            ("ja", ["SIMPLEハック", "COMPLEXハック", "ポータルキーを要求", "NO KEY", "キーのみ", "無効なコマンド"]),
            ("ko", ["간단한 해킹", "복잡한 해킹", "키 요청", "키 없음", "키만", "잘못된 명령"]),
        ]
        func renderNoticeBand(_ text: String, bandWidth: Int, bandHeight: Int) throws -> CGImage {
            let ctx = try #require(CGContext(data: nil, width: bandWidth, height: bandHeight,
                                             bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.setFillColor(red: 0.03, green: 0.03, blue: 0.05, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: bandWidth, height: bandHeight))

            let fontSize = Double(bandHeight) * 0.22
            let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
            let white = CGColor(red: 0.92, green: 0.92, blue: 0.95, alpha: 1)
            let attr = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): white,
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let boxW = max(Double(bandWidth) * 0.28, min(Double(bandWidth) * 0.72, Double(bounds.width) + 44.0))
            let boxH = Double(bandHeight) * 0.47
            let boxX = (Double(bandWidth) - boxW) * 0.5
            let boxY = (Double(bandHeight) - boxH) * 0.5

            // Draw notice box border (matches Ingress notice frame detected by CommandNoticeDetector).
            ctx.setStrokeColor(red: 0.75, green: 0.55, blue: 0.85, alpha: 1)
            ctx.setLineWidth(2.0)
            ctx.stroke(CGRect(x: boxX, y: boxY, width: boxW, height: boxH))

            // Draw centered text inside the box.
            let textX = (Double(bandWidth) - Double(bounds.width)) * 0.5 - Double(bounds.minX)
            let textY = (Double(bandHeight) - Double(bounds.height)) * 0.5 - Double(bounds.minY)
            ctx.textPosition = CGPoint(x: textX, y: textY)
            CTLineDraw(line, ctx)
            return try #require(ctx.makeImage())
        }

        let detector = CommandNoticeDetector()
        let resolutions: [(Int, Int)] = [(562, 158), (603, 170)]
        for (bw, bh) in resolutions {
            for (lang, phrases) in languageNotices {
                var boxes: [(phrase: String, widthFrac: Double, sig: [UInt8])] = []
                for phrase in phrases {
                    let img = try renderNoticeBand(phrase, bandWidth: bw, bandHeight: bh)
                    let detected = try detector.detect(img)
                    let box = try #require(detected, "\(lang) '\(phrase)' at \(bw)x\(bh) not detected")
                    boxes.append((phrase, Double(box.rect.width) / Double(bw), box.signature))
                }
                for i in 0..<boxes.count {
                    for j in (i + 1)..<boxes.count {
                        let a = boxes[i], b = boxes[j]
                        let matched = CommandNoticeCapture.noticesMatch(a.sig, widthA: a.widthFrac,
                                                                        b.sig, widthB: b.widthFrac)
                        let sim = CommandNoticeCapture.noticeSimilarity(a.sig, b.sig)
                        #expect(!matched,
                                "\(lang) \(bw)x\(bh) COLLISION '\(a.phrase)' vs '\(b.phrase)': totalDiff=\(sim.totalDiff) totalIoU=\(sim.totalIoU) maxQuadDiff=\(sim.maxQuadrantDiff) minQuadIoU=\(sim.minQuadrantIoU)")
                    }
                }
            }
        }
    }
}
