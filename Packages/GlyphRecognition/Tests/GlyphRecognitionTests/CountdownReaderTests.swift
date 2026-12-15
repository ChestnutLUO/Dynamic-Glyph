import CoreGraphics
import CoreText
import Foundation
import Testing
import GlyphRecognition
@testable import GlyphRecognitionImages

/// The cooldown banner and the drone timer drawn onto the field run's drone
/// frame (`Phases/field-00666.png`), in the geometry measured on the
/// long English and Japanese recordings, with the fonts named so the text is
/// the same on every Mac (see `DroneFooterReadTests.footer`).
enum CountdownDrawing {
    /// The frame with a cooldown banner: a navy band whose bright lines sit
    /// at 37.7 and 45.3% of the height (one text line) or 36.2 and 46.8% (two),
    /// as on the recordings, and `lines` of white text in `fontName`.
    static func banner(_ lines: [String], fontName: String = "Helvetica", onto base: CGImage? = nil) throws -> CGImage {
        let frame = try base ?? DroneFooterProbeTests.drone()
        let width = Double(frame.width), height = Double(frame.height)
        let canvas = try #require(CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        let (topFraction, bottomFraction) = lines.count > 1 ? (0.362, 0.468) : (0.377, 0.453)
        // Core Graphics counts rows from the bottom.
        let top = height * (1 - topFraction), bottom = height * (1 - bottomFraction)
        canvas.setFillColor(CGColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 1))
        canvas.fill(CGRect(x: width * 0.017, y: bottom, width: width * 0.973, height: top - bottom))
        canvas.setFillColor(CGColor(red: 0.67, green: 0.67, blue: 0.70, alpha: 1))
        canvas.fill(CGRect(x: width * 0.017, y: top - 2, width: width * 0.973, height: 2))
        canvas.fill(CGRect(x: width * 0.017, y: bottom, width: width * 0.973, height: 1))
        let font = CTFontCreateWithName(fontName as CFString, 19, nil)
        #expect(CTFontCopyPostScriptName(font) as String == fontName, "the font \(fontName) is not on this Mac")
        let lineHeight = (top - bottom) / Double(lines.count + 1)
        for (index, text) in lines.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            canvas.textMatrix = .identity
            canvas.textPosition = CGPoint(x: (width - lineWidth) / 2, y: top - lineHeight * Double(index + 1) - 6)
            CTLineDraw(line, canvas)
        }
        return try #require(canvas.makeImage())
    }

    /// What lies behind a banner drawn by `overMap`: a near-black ground, or
    /// a bright busy map from a seed.
    enum Ground: Sendable, CustomTestStringConvertible {
        case dark
        case map(seed: UInt64)

        var testDescription: String {
            switch self {
            case .dark: "dark ground"
            case .map(let seed): "map \(seed)"
            }
        }
    }

    /// A 603x1311 frame as on a report, where the banner showed
    /// over the map. The map is bright: a blue ground, light links, white
    /// particles, pink portal markers, and two light lines across the whole
    /// width at 36 and 47% of the height with no dark band between them.
    /// With `button`, the game's round button sits behind the band's right
    /// end, its white glyph right after the message's unit and its white
    /// timer below it, as the report's frames show them. With `text`, the
    /// banner as the game draws it over them: a navy band at 85%, through
    /// which they show dimmed (the report's band read about (14, 23, 64), the
    /// button's glyph (55, 53, 77)), two light lines at 37.7 and 45.3%, and
    /// the message in the game's pink, ending at 87.5% of the width.
    static func overMap(_ text: String?, on ground: Ground, button: Bool = true) throws -> CGImage {
        let width = 603, height = 1311
        let canvas = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        // Core Graphics counts rows from the bottom.
        func y(_ fraction: Double) -> Double { Double(height) * (1 - fraction) }
        switch ground {
        case .dark:
            canvas.setFillColor(CGColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1))
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        case .map(let seed):
            var state = seed
            func random() -> Double {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return Double(state >> 11) / Double(1 << 53)
            }
            canvas.setFillColor(CGColor(red: 0.12, green: 0.30, blue: 0.75, alpha: 1))
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
            canvas.setLineWidth(3)
            canvas.setStrokeColor(CGColor(red: 0.6, green: 0.85, blue: 1, alpha: 0.9))
            for _ in 0..<40 {
                canvas.move(to: CGPoint(x: random() * Double(width), y: random() * Double(height)))
                canvas.addLine(to: CGPoint(x: random() * Double(width), y: random() * Double(height)))
                canvas.strokePath()
            }
            canvas.setFillColor(CGColor(red: 0.85, green: 0.95, blue: 1, alpha: 1))
            for fraction in [0.36, 0.47] {
                canvas.fill(CGRect(x: 0, y: y(fraction), width: Double(width), height: 2))
            }
            canvas.setFillColor(CGColor(gray: 1, alpha: 1))
            for _ in 0..<900 {
                let size = 2 + random() * 4
                canvas.fillEllipse(in: CGRect(x: random() * Double(width), y: random() * Double(height),
                                              width: size, height: size))
            }
            canvas.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.75, alpha: 1))
            for _ in 0..<25 {
                let size = 8 + random() * 10
                canvas.fillEllipse(in: CGRect(x: random() * Double(width), y: random() * Double(height),
                                              width: size, height: size))
            }
        }
        let textEnd = Double(width) * 0.875
        if button {
            let ring = CGRect(x: Double(width) * 0.895 - 27, y: y(0.404) - 27, width: 54, height: 54)
            canvas.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1))
            canvas.fillEllipse(in: ring)
            canvas.setStrokeColor(CGColor(gray: 0.95, alpha: 1))
            canvas.setLineWidth(3)
            canvas.strokeEllipse(in: ring)
            draw("k", fontName: "Helvetica-Bold", size: 26, colour: CGColor(gray: 1, alpha: 1),
                     at: CGPoint(x: textEnd + 1, y: y(0.423)), on: canvas)
            draw("5d 18h", fontName: "Helvetica", size: 17, colour: CGColor(gray: 1, alpha: 1),
                     at: CGPoint(x: ring.midX - 25, y: y(0.438)), on: canvas)
        }
        if let text {
            let top = y(0.377), bottom = y(0.453)
            canvas.setFillColor(CGColor(red: 0.04, green: 0.06, blue: 0.16, alpha: 0.85))
            canvas.fill(CGRect(x: 0, y: bottom, width: Double(width), height: top - bottom))
            canvas.setFillColor(CGColor(red: 0.85, green: 0.70, blue: 0.62, alpha: 1))
            canvas.fill(CGRect(x: 0, y: top - 2, width: Double(width), height: 2))
            canvas.fill(CGRect(x: 0, y: bottom, width: Double(width), height: 2))
            let font = CTFontCreateWithName("Helvetica" as CFString, 26, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font]))
            draw(text, fontName: "Helvetica", size: 26, colour: CGColor(red: 0.86, green: 0.2, blue: 0.33, alpha: 1),
                     at: CGPoint(x: textEnd - CTLineGetTypographicBounds(line, nil, nil, nil), y: y(0.423)),
                     on: canvas)
        }
        return try #require(canvas.makeImage())
    }

    private static func draw(_ text: String, fontName: String, size: Double, colour: CGColor, at point: CGPoint,
                             on canvas: CGContext) {
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        #expect(CTFontCopyPostScriptName(font) as String == fontName, "the font \(fontName) is not on this Mac")
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour]))
        canvas.textMatrix = .identity
        canvas.textPosition = point
        CTLineDraw(line, canvas)
    }

    /// The frame with `text` in the drone timer's pink, in its box above MOVE:
    /// the median of the timer's pink pixels on the drone recording.
    static func timer(_ text: String, fontName: String = "Helvetica-Bold") throws -> CGImage {
        let frame = try DroneFooterProbeTests.drone()
        let width = Double(frame.width), height = Double(frame.height)
        let canvas = try #require(CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        let box = DroneTimerProbe.textRect(width: frame.width, height: frame.height)
        canvas.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 1))
        canvas.fill(CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height))
        let font = CTFontCreateWithName(fontName as CFString, 30, nil)
        #expect(CTFontCopyPostScriptName(font) as String == fontName, "the font \(fontName) is not on this Mac")
        // In the canvas's own space, so the pixels hold these values exactly.
        let pink = try #require(CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                        components: [218 / 255, 105 / 255, 132 / 255, 1]))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): pink]))
        let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        canvas.textMatrix = .identity
        canvas.textPosition = CGPoint(x: box.midX - lineWidth / 2, y: height - box.maxY + 12)
        CTLineDraw(line, canvas)
        return try #require(canvas.makeImage())
    }
}

@Suite("Cooldown banner detector")
struct CooldownBannerDetectorTests {
    @Test("A drawn banner is found with its lines, from a render and from BGRA planes alike")
    func found() throws {
        let image = try CountdownDrawing.banner(["Portal running hot. Cooldown in 118s"])
        let banner = try #require(try CooldownBannerDetector.detect(image: image))
        let height = Double(image.height)
        #expect(abs(Double(banner.topLine) / height - 0.377) < 0.003)
        #expect(abs(Double(banner.bottomLine) / height - 0.453) < 0.003)
        #expect(Self.planes(image) { CooldownBannerDetector.detect(planes: $0) } == banner)
        let two = try #require(try CooldownBannerDetector.detect(image: CountdownDrawing.banner(
            ["ポータルはまだヒート状態です。クー", "ルダウンまで残り151秒"], fontName: "HiraginoSans-W3")))
        #expect(abs(Double(two.bottomLine - two.topLine) / height - 0.106) < 0.004)
    }

    @Test("No fixture frame without the banner is a candidate")
    func fixturesAreNot() throws {
        let directory = try ReferenceData.fixturesDirectory
        let files = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "png" }
        var checked = 0
        for url in files {
            guard let image = ImageDecoder.cgImage(from: try Data(contentsOf: url)), image.height >= 100,
                  image.height > image.width else { continue }
            checked += 1
            #expect(try CooldownBannerDetector.detect(image: image) == nil, "\(url.lastPathComponent)")
        }
        #expect(checked >= 40, "\(checked) portrait fixtures checked")
    }

    @Test("A banner without its lines, or lines too far from the middle, is not one")
    func shapes() throws {
        let plain = try DroneFooterProbeTests.drone()
        #expect(try CooldownBannerDetector.detect(image: plain) == nil)
        // A luma map with only one bright line.
        let height = 1310, width = 602
        let oneLine = CooldownBannerDetector.detect(width: width, height: height) { _, y in y == 494 ? 170 : 15 }
        #expect(oneLine == nil)
        let pair = CooldownBannerDetector.detect(width: width, height: height) { _, y in y == 494 || y == 593 ? 170 : 15 }
        #expect(pair?.topLine == 494 && pair?.bottomLine == 593)
        let bright = CooldownBannerDetector.detect(width: width, height: height) { _, y in y == 494 || y == 593 ? 170 : 120 }
        #expect(bright == nil, "a light band between the lines")
        let low = CooldownBannerDetector.detect(width: width, height: height) { _, y in y == 560 || y == 650 ? 170 : 15 }
        #expect(low == nil, "centred at 46%")
        let thick = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            (480..<494).contains(y) || y == 593 ? 170 : 15
        }
        #expect(thick == nil, "a bar, not a line")
    }

    @Test("A 562x1218 banner whose two-row bottom line sits at 93–94 is found, even over a bright map, while low-contrast bands are rejected")
    func scaledDownBottomLine() {
        let width = 562, height = 1218
        // Exact vertical profile measured on iPhone 13 mini recordings:
        // top line 461...462 at 133/130, bottom line 553...554 at 94/93, interior 10–21.
        let mini = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            switch y {
            case 461: 133
            case 462: 130
            case 463: 21
            case 552: 12
            case 553: 94
            case 554: 93
            case 464..<552: 10
            default: 5
            }
        }
        #expect(mini == CooldownBannerDetector.Banner(topLine: 462, bottomLine: 553))
        // Over a bright map (luma 120 outside the banner's 1-px dark outer margin):
        // the strict top line pairs with the fallback bottom line because contrast
        // is checked against the dark interior, not the bright map outside.
        let overBrightMap = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            switch y {
            case 460: 19
            case 461: 133
            case 462: 130
            case 463: 21
            case 552: 12
            case 553: 94
            case 554: 93
            case 555: 8
            case 464..<552: 10
            default: 120
            }
        }
        #expect(overBrightMap == CooldownBannerDetector.Banner(topLine: 462, bottomLine: 553))
        // A plain dark rectangle sitting on a uniform 90-grey ground (step edge,
        // not a thin bright line) is rejected.
        let darkBoxOnGrey = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            (463..<553).contains(y) ? 10 : 90
        }
        #expect(darkBoxOnGrey == nil)
        // A dim line without at least 40 grey levels of contrast against the
        // interior (e.g. 88 against a 60 interior) is rejected.
        let lowContrast = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            switch y {
            case 461: 133
            case 462: 130
            case 553, 554: 88
            case 463..<553: 60
            default: 10
            }
        }
        #expect(lowContrast == nil)
    }

    @Test("Fallback pairing prefers a strict-line anchor over a dim background line, supports dual fallback lines, and enforces per-column brightness+contrast thresholds")
    func fallbackPriorityAndBoundaries() throws {
        let width = 562, height = 1218
        // Multi-candidate competition: a dim background line at y=415 (80)
        // must not displace the true strict top border at y=461..462 (133/130).
        let competing = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            switch y {
            case 415: 80
            case 461: 133
            case 462: 130
            case 553: 94
            case 554: 93
            default: 10
            }
        }
        #expect(competing == CooldownBannerDetector.Banner(topLine: 462, bottomLine: 553))

        // Both lines below 100 (dual fallback) still match when both clear 75
        // and +40 interior contrast.
        let dualFallback = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            switch y {
            case 461, 462, 553, 554: 93
            default: 10
            }
        }
        #expect(dualFallback == CooldownBannerDetector.Banner(topLine: 462, bottomLine: 553))

        // Same-column requirement: 2 columns fail brightness (60 vs 10) and 2
        // different columns fail contrast (80 vs 60) -> only 20/24 satisfy both -> reject.
        let xs = (0..<CooldownBannerDetector.columns).map {
            Int(Double(width) * (CooldownBannerDetector.columnStart
                + (CooldownBannerDetector.columnEnd - CooldownBannerDetector.columnStart)
                * (Double($0) + 0.5) / Double(CooldownBannerDetector.columns)))
        }
        let splitFail = CooldownBannerDetector.detect(width: width, height: height) { x, y in
            if y == 461 || y == 462 { return 133 }
            if y == 553 {
                if x == xs[0] || x == xs[1] { return 60 }
                return 80
            }
            if y == 551 {
                if x == xs[2] || x == xs[3] { return 60 }
                return 10
            }
            return 10
        }
        #expect(splitFail == nil)

        // Exact thresholds: 75/74 brightness, 40/39 contrast, 22/21 passing columns,
        // and minimum height = 100 bounds safety.
        let atFloor = CooldownBannerDetector.detect(width: width, height: height) { x, y in
            if y == 461 { return 133 }
            if y == 553 { return (x == xs[0] || x == xs[1]) ? 74 : 75 }
            if y == 551 { return 35 } // 75 - 35 == 40
            return 10
        }
        #expect(atFloor == CooldownBannerDetector.Banner(topLine: 461, bottomLine: 553))

        let belowBrightness = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            if y == 461 { return 133 }
            if y == 553 { return 74 }
            return 10
        }
        #expect(belowBrightness == nil)

        let belowContrast = CooldownBannerDetector.detect(width: width, height: height) { _, y in
            if y == 461 { return 133 }
            if y == 553 { return 75 }
            if y == 551 { return 36 } // 75 - 36 == 39
            return 10
        }
        #expect(belowContrast == nil)

        let only21Columns = CooldownBannerDetector.detect(width: width, height: height) { x, y in
            if y == 461 { return 133 }
            if y == 553 { return (x == xs[0] || x == xs[1] || x == xs[2]) ? 74 : 75 }
            return 10
        }
        #expect(only21Columns == nil)

        let minHeight = CooldownBannerDetector.detect(width: 60, height: 100) { _, y in
            (y == 37 || y == 45) ? 90 : 10
        }
        #expect(minHeight == CooldownBannerDetector.Banner(topLine: 37, bottomLine: 45))

        // NV12 video-range, BGRA and CGImage agree on the fallback path.
        let canvas = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.setFillColor(CGColor(gray: 10 / 255.0, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Core Graphics counts from bottom: yTop=461..462, yBot=553..554.
        canvas.setFillColor(CGColor(gray: 133 / 255.0, alpha: 1))
        canvas.fill(CGRect(x: 0, y: height - 463, width: width, height: 2))
        canvas.setFillColor(CGColor(gray: 94 / 255.0, alpha: 1))
        canvas.fill(CGRect(x: 0, y: height - 555, width: width, height: 2))
        let image = try #require(canvas.makeImage())
        let expected = CooldownBannerDetector.Banner(topLine: 462, bottomLine: 553)
        #expect(try CooldownBannerDetector.detect(image: image) == expected)
        #expect(Self.planes(image) { CooldownBannerDetector.detect(planes: $0) } == expected)
        var yPlane = [UInt8](repeating: 25, count: width * height) // video-range ~10
        for row in 461...462 { for x in 0..<width { yPlane[row * width + x] = 130 } } // ~133 full
        for row in 553...554 { for x in 0..<width { yPlane[row * width + x] = 97 } }  // ~94 full
        let nv12Banner = yPlane.withUnsafeBytes { raw -> CooldownBannerDetector.Banner? in
            let planes = FramePlanes(format: .nv12(videoRange: true), width: width, height: height,
                                     base: raw.baseAddress!, bytesPerRow: width, chroma: nil, chromaBytesPerRow: 0)
            return CooldownBannerDetector.detect(planes: planes)
        }
        #expect(nv12Banner == expected)
    }

    @Test("A banner is found over a dark ground and over a bright busy map with a round button behind its right end",
          arguments: [CountdownDrawing.Ground.dark, .map(seed: 3), .map(seed: 7), .map(seed: 11)])
    func overMap(_ ground: CountdownDrawing.Ground) throws {
        let image = try CountdownDrawing.overMap("Portal running hot. Cooldown in 42s", on: ground)
        let banner = try #require(try CooldownBannerDetector.detect(image: image))
        let height = Double(image.height)
        #expect(abs(Double(banner.topLine) / height - 0.377) < 0.003)
        #expect(abs(Double(banner.bottomLine) / height - 0.453) < 0.003)
        #expect(Self.planes(image) { CooldownBannerDetector.detect(planes: $0) } == banner)
    }

    @Test("A bright busy map without a banner is not one, though light lines cross it at the banner's spacing",
          arguments: [UInt64(3), 7, 11])
    func mapIsNot(_ seed: UInt64) throws {
        for button in [true, false] {
            let image = try CountdownDrawing.overMap(nil, on: .map(seed: seed), button: button)
            #expect(try CooldownBannerDetector.detect(image: image) == nil, "button \(button)")
            #expect(Self.planes(image) { CooldownBannerDetector.detect(planes: $0) } == nil, "button \(button)")
        }
    }

    /// `body` with `image`'s pixels as BGRA planes.
    static func planes<T>(_ image: CGImage, _ body: (FramePlanes) -> T) -> T {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        return bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return body(FramePlanes(format: .bgra, width: width, height: height,
                                    base: UnsafeRawPointer(buffer.baseAddress!), bytesPerRow: width * 4))
        }
    }
}

@Suite("Countdown text reads", .serialized, .timeLimit(.minutes(3)))
struct CountdownTextReadTests {
    static func readBanner(_ image: CGImage, _ language: GameLanguage) throws -> CountdownTextReader.Outcome {
        let banner = try #require(try CooldownBannerDetector.detect(image: image))
        let crop = try #require(image.cropping(to: banner.textRect(width: image.width)))
        return try CountdownTextReader.read(crop, kind: .portal, language: language, text: GameText(language))
    }

    @Test("Each language's drawn message reads with its seconds", arguments: [
        (GameLanguage.english, ["Portal running hot. Cooldown in 118s"], "Helvetica", 118, "en"),
        (.english, ["Portal running hot. Cooldown in 7s"], "Helvetica", 7, "en"),
        (.japanese, ["ポータルはまだヒート状態です。クー", "ルダウンまで残り151秒"], "HiraginoSans-W3", 151, "ja"),
        (.korean, ["포탈 과열! 필요 냉각 시간: 42초"], "AppleSDGothicNeo-Regular", 42, "ko"),
        (.traditionalChinese, ["能量塔過熱。尚需93秒冷卻。"], "PingFangTC-Regular", 93, "zh-Hant"),
        (.simplifiedChinese, ["能量塔过热。尚需300秒冷却。"], "PingFangSC-Regular", 300, "zh-Hans"),
    ])
    func languages(_ sample: (GameLanguage, [String], String, Int, String)) throws {
        let image = try CountdownDrawing.banner(sample.1, fontName: sample.2)
        #expect(try Self.readBanner(image, sample.0) == .seconds(sample.3, language: sample.4))
    }

    @Test("The message is read when the game's round button shows through the band right after its unit",
          arguments: [CountdownDrawing.Ground.dark, .map(seed: 3)])
    func buttonBehindUnit(_ ground: CountdownDrawing.Ground) throws {
        let image = try CountdownDrawing.overMap("Portal running hot. Cooldown in 42s", on: ground)
        #expect(try Self.readBanner(image, .english) == .seconds(42, language: "en"))
    }

    @Test("A clear message, or other text, gets no second look")
    func noSecondLook() throws {
        let samples: [(String, CountdownTextReader.Outcome)] = [
            ("Portal running hot. Cooldown in 118s", .seconds(118, language: "en")), ("Portal not in range", .otherText),
        ]
        for (text, expected) in samples {
            let image = try CountdownDrawing.banner([text])
            let banner = try #require(try CooldownBannerDetector.detect(image: image))
            let crop = try #require(image.cropping(to: banner.textRect(width: image.width)))
            let read = try CountdownTextReader.reading(crop, kind: .portal, language: .english, text: GameText(.english))
            #expect(read.outcome == expected, "\(text)")
            #expect(read.letteringLines == nil, "\(text)")
        }
    }

    @Test("Which first looks get a second: the message's opening words read clear, with digits right after them")
    func digitsAfterOpening() {
        let line = CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.4)
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let english: [(String, Double, String?)] = [
            ("Portal running hot. Cooldown in 42$k", 1, "42"),
            ("Portal running hot. Cooldown in 935", 1, "935"),
            ("Portal running hot. Cooldown in $k", 1, nil),
            ("Portal running hot. Cooldown in 42$k", 0.5, nil),
            ("Portal not in range", 1, nil),
            ("0/10 BOUNTIES", 1, nil),
            ("Scanner overload. Too many items. 5d 19h", 1, nil),
        ]
        for (text, confidence, expected) in english {
            #expect(CountdownTextReader.digitsAfterOpening([(text, confidence, line)], language: .english) == expected,
                    "\(text) at \(confidence)")
        }
        let japanese = CountdownTextReader.digitsAfterOpening(
            [("ルダウンまで残り１５１5", 1, bottom), ("ポータルはまだヒート状態です。クー", 1, top)], language: .japanese)
        #expect(japanese == "1515", "full-width digits, lines joined top to bottom")
        // The button's timer, read as its own line below the message, lends
        // the message no digits.
        let timer = CountdownTextReader.digitsAfterOpening(
            [("5d 18h", 1, bottom), ("Portal running hot. Cooldown in 425", 1, top)], language: .english)
        #expect(timer == "425")
    }

    @Test("A second look at the lettering supplies only the unit: its number must be exactly the first look's digits")
    func secondLook() {
        let english = GameText(.english), line = CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.4)
        let cases: [(digits: String, lettering: String, expected: CountdownTextReader.Outcome)] = [
            ("42", "Portal running hot. Cooldown in 42s", .seconds(42, language: "en")),
            ("134", "Portal running hot. Cooldown in 134s", .seconds(134, language: "en")),
            // The first look read the unit as a digit: 93 or 935, 134 or
            // 1345, so the second look does not choose.
            ("935", "Portal running hot. Cooldown in 93s", .nothing),
            ("1345", "Portal running hot. Cooldown in 134s", .nothing),
            // The first look read a trailing 5 and garbled the unit; a
            // lettering that lost that 5 states another number.
            ("45", "Portal running hot. Cooldown in 4s", .nothing),
            // The lettering misread a digit: refused, never a guess.
            ("565", "Portal running hot. Cooldown in 55s", .nothing),
            ("42", "Portal running hot. Cooldown in 43s", .nothing),
            ("935", "Portal running hot. Cooldown in 9s", .nothing),
            ("4", "Portal running hot. Cooldown in 42s", .nothing),
            ("938", "Portal running hot. Cooldown in 93s", .nothing),
            // The unit must still follow the number.
            ("42", "Portal running hot. Cooldown in 42", .nothing),
            ("42", "Portal running hot. Cooldown in 42sk", .nothing),
            ("42", "Portal not in range", .nothing),
        ]
        for sample in cases {
            let outcome = CountdownTextReader.secondLook([(sample.lettering, 1, line)], digits: sample.digits,
                                                         language: .english, text: english)
            #expect(outcome == sample.expected, "\(sample.digits), then \(sample.lettering)")
        }
        let unclear = CountdownTextReader.secondLook([("Portal running hot. Cooldown in 42s", 0.5, line)], digits: "42",
                                                     language: .english, text: english)
        #expect(unclear == .nothing, "the second look's lines keep the floor")
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let lettering: [CountdownTextReader.Line] = [("ポータルはまだヒート状態です。クー", 1, top),
                                                      ("ルダウンまで残り151秒", 1, bottom)]
        #expect(CountdownTextReader.secondLook(lettering, digits: "151", language: .japanese,
                                               text: GameText(.japanese)) == .seconds(151, language: "ja"))
        #expect(CountdownTextReader.secondLook(lettering, digits: "1515", language: .japanese,
                                               text: GameText(.japanese)) == .nothing)
    }

    @Test("The lettering keeps the banner's pink and drops what shows through the band")
    func lettering() throws {
        // The report's colours: pink lettering, the button's grey glyph, the band.
        let samples: [(red: UInt8, green: UInt8, blue: UInt8, ink: UInt8)] = [
            (160, 48, 81, 31), (200, 74, 116, 3), (55, 53, 77, 251), (14, 23, 64, 255), (240, 240, 240, 255),
        ]
        let pixels = samples.flatMap { [$0.red, $0.green, $0.blue] }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(CGImage(width: samples.count, height: 1, bitsPerComponent: 8, bitsPerPixel: 24,
                                         bytesPerRow: samples.count * 3, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false,
                                         intent: .defaultIntent))
        let lettering = try CountdownTextReader.lettering(image)
        #expect(lettering.width == samples.count && lettering.height == 1)
        let grey = try ImageDecoder.decode(lettering)
        #expect((0..<samples.count).map { grey[$0, 0] } == samples.map(\.ink))
    }

    @Test("Another message in the banner is clear other text, and stops its reads")
    func otherMessage() throws {
        let image = try CountdownDrawing.banner(["Portal not in range"])
        #expect(try Self.readBanner(image, .english) == .otherText)
    }

    @Test("The drone timer reads as seconds; 0:00 reads as ready")
    func droneTimer() throws {
        for (text, expected) in [("59:58", CountdownTextReader.Outcome.seconds(3598, language: nil)), ("0:00", .ready)] {
            let image = try CountdownDrawing.timer(text)
            let crop = try #require(image.cropping(to: DroneTimerProbe.textRect(width: image.width, height: image.height)))
            let outcome = try CountdownTextReader.read(crop, kind: .drone, language: .english, text: GameText(.english))
            #expect(outcome == expected, "\(text)")
        }
    }

    @Test("The drone timer at 0:00 is ready, with the mark the recording showed beside it, and no countdown is")
    func droneReady() {
        let top = CGRect(x: 0.1, y: 0.4, width: 0.8, height: 0.3)
        for (line, ready) in [("0:00", true), ("0:001", true), ("L0:001", true), ("00:00", true),
                              ("0:01", false), ("0:05", false), ("10:00", false), ("1:00:00", false),
                              ("000", false), ("0:0", false)] {
            #expect(CountdownTextReader.showsDroneReady(line) == ready, "\(line)")
            let outcome = CountdownTextReader.outcome([(line, 1, top)], kind: .drone, language: .english,
                                                      text: GameText(.english))
            if ready { #expect(outcome == .ready, "\(line)") } else { #expect(outcome != .ready, "\(line)") }
        }
    }

    @Test("Lines are ordered top to bottom and a line below the floor is no other message")
    func lineDecisions() {
        let text = GameText(.japanese)
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let split = CountdownTextReader.outcome([("ルダウンまで残り151秒", 1, bottom), ("ポータルはまだヒート状態です。クー", 1, top)],
                                                kind: .portal, language: .japanese, text: text)
        #expect(split == .seconds(151, language: "ja"))
        let misread = CountdownTextReader.outcome([("・ルダウンまで残り23秒", 0.3, bottom), ("ポコタル", 0.3, top)],
                                                  kind: .portal, language: .japanese, text: text)
        #expect(misread == .nothing)
        let halfClear = CountdownTextReader.outcome([("ルダウンまで残り23秒", 1, bottom), ("ポコタル", 0.3, top)],
                                                    kind: .portal, language: .japanese, text: text)
        #expect(halfClear == .nothing, "an unclear line may be the message's other half")
        let english = GameText(.english), line = CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.4)
        let misreadNumber = CountdownTextReader.outcome([("Portal running hot. Cooldown in 1345", 1, line)],
                                                        kind: .portal, language: .english, text: english)
        #expect(misreadNumber == .nothing, "a number the rule refuses is read again, not another message")
        let other = CountdownTextReader.outcome([("Portal not in range", 1, line)],
                                                kind: .portal, language: .english, text: english)
        #expect(other == .otherText)
    }

    @Test("Clear text with a digit that is no cooldown comes back as its text; the message with a misread number does not")
    func textWithDigits() {
        let english = GameText(.english)
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let counter = CountdownTextReader.outcome([("0/10 BOUNTIES", 1, top)], kind: .portal,
                                                  language: .english, text: english)
        #expect(counter == .textWithDigits("010bounties"))
        let message = CountdownTextReader.outcome([("5d 19h", 1, bottom), ("Scanner overload. Too many items.", 1, top)],
                                                  kind: .portal, language: .english, text: english)
        #expect(message == .textWithDigits("scanneroverloadtoomanyitems5d19h"), "joined top to bottom")
        let unclear = CountdownTextReader.outcome([("0/10 BOUNTIES", 0.4, top)], kind: .portal,
                                                  language: .english, text: english)
        #expect(unclear == .nothing, "a line below the floor may be anything")
        // The cooldown message itself, with a number the rule refuses, in
        // each recorded language: read again, never counted as other text.
        let misreads: [(GameLanguage, [CountdownTextReader.Line])] = [
            (.english, [("Portal running hot. Cooldown in 1345", 1, top)]),
            (.english, [("Agent", 1, top), ("Portal running hot. Cooldown in 935", 1, bottom)]),
            (.japanese, [("ポータルはまだヒート状態です。クー", 1, top), ("ルダウンまで残り1515", 1, bottom)]),
            (.simplifiedChinese, [("能量塔过热。尚需495冷却。", 1, top)]),
        ]
        for (language, lines) in misreads {
            let outcome = CountdownTextReader.outcome(lines, kind: .portal, language: language, text: GameText(language))
            #expect(outcome == .nothing, "\(lines.map(\.text))")
        }
        let drone = CountdownTextReader.outcome([("0/10 BOUNTIES", 1, top)], kind: .drone,
                                                language: .english, text: english)
        #expect(drone == .nothing, "the drone timer box has no other messages")
    }

    @Test("The burnout message reads as the seconds until the portal resets, over two lines as the recording showed it")
    func burnout() {
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let chinese = GameText(.simplifiedChinese)
        // Vision's lines and confidences on the recording.
        for confidence in [1.0, 0.5] {
            let outcome = CountdownTextReader.outcome([("03:29:05 后重置。", 0.5, bottom), ("能量塔过热故障。该能量塔将在", confidence, top)],
                                                      kind: .portal, language: .simplifiedChinese, text: chinese)
            #expect(outcome == .burnout(12_545, language: "zh-Hans"), "\(confidence)")
        }
        let line = CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.4)
        let english = CountdownTextReader.outcome([("Portal burned out. The Portal will reset in 03:29:05.", 1, line)],
                                                  kind: .portal, language: .english, text: GameText(.english))
        #expect(english == .burnout(12_545, language: "en"))
        // A misread time is the message read again, not other text.
        for lines: [CountdownTextReader.Line] in [[("03:29 后重置。", 1, bottom), ("能量塔过热故障。该能量塔将在", 1, top)],
                                                  [("O3:29:05 后重置。", 1, bottom), ("能量塔过热故障。该能量塔将在", 1, top)]] {
            let outcome = CountdownTextReader.outcome(lines, kind: .portal, language: .simplifiedChinese, text: chinese)
            #expect(outcome == .nothing, "\(lines.map(\.text))")
        }
        let misread = CountdownTextReader.outcome([("Portal burned out. The Portal will reset in 03:29:5.", 1, line)],
                                                  kind: .portal, language: .english, text: GameText(.english))
        #expect(misread == .nothing)
        let timeless = CountdownTextReader.outcome(
            [("Portal burned out. It may take significant time for the Portal to reset.", 1, line)],
            kind: .portal, language: .english, text: GameText(.english))
        #expect(timeless == .otherText, "the message without a time ends the banner's reads")
        let misreadTime: [CountdownTextReader.Line] = [("Portal burned out. The Portal will reset in 03:29:5.", 1, line)]
        #expect(CountdownTextReader.digitsAfterOpening(misreadTime, language: .english) == nil
                && CountdownTextReader.clockSeconds(misreadTime).isEmpty,
                "a misread time gets no second look")
    }

    @Test("The burnout message over the round button and its timer reads at the second look, with the first look's time",
          arguments: [("BurnoutBanner/burnout-en-stray-s.png", 13_654), ("BurnoutBanner/burnout-en-timer-line.png", 13_552)])
    func burnoutOverButton(_ sample: (String, Int)) throws {
        let crop = try DroneFooterProbeTests.fixture(sample.0)
        let read = try CountdownTextReader.reading(crop, kind: .portal, language: .english, text: GameText(.english))
        #expect(read.outcome == .burnout(sample.1, language: "en"))
        let lettering = try #require(read.letteringLines, "the first look alone gave no burnout")
        #expect(!lettering.contains { $0.text.contains("13h") || $0.text.contains("13d") }, "the button's timer is gone")
    }

    @Test("A burnout's second look confirms only a time the first look read")
    func burnoutSecondLook() {
        let top = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.3), bottom = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.3)
        let english = GameText(.english)
        let message: [CountdownTextReader.Line] = [("Portal burned out. The Portal will", 1, top),
                                                   ("reset in 03:47:34.", 1, bottom)]
        #expect(CountdownTextReader.burnoutSecondLook(message, clocks: [13_654], language: .english, text: english)
                == .burnout(13_654, language: "en"))
        #expect(CountdownTextReader.burnoutSecondLook(message, clocks: [13_653], language: .english, text: english) == nil,
                "the lettering never supplies a time")
        #expect(CountdownTextReader.burnoutSecondLook([("Portal running hot. Cooldown in 42s", 1, top)], clocks: [42],
                                                      language: .english, text: english) == nil)
        let first: [CountdownTextReader.Line] = [("Portal burned out. The Portal wills", 1, top),
                                                 ("reset in 03:47:34.", 1, bottom),
                                                 ("13d 13h", 1, CGRect(x: 0.8, y: 0.05, width: 0.15, height: 0.2))]
        #expect(CountdownTextReader.outcome(first, kind: .portal, language: .english, text: english)
                == .textWithDigits("portalburnedouttheportalwillsresetin03473413d13h"), "the session's first look")
        #expect(CountdownTextReader.clockSeconds(first) == [13_654])
        #expect(CountdownTextReader.clockSeconds([("0/10 BOUNTIES", 1, top)]).isEmpty,
                "a bounty counter gets no second look")
    }

    /// Lines top to bottom, each in a box of its own.
    static func stacked(_ lines: [(String, Double)]) -> [CountdownTextReader.Line] {
        lines.enumerated().map { index, line in
            (line.0, line.1, CGRect(x: 0.1, y: 0.9 - 0.2 * Double(index + 1), width: 0.8, height: 0.15))
        }
    }

    @Test("The sessions' burnout reads: the message in every language, the button's timer only at the second look")
    func burnoutSessionLines() {
        let chinese = GameText(.simplifiedChinese)
        func read(_ lines: [(String, Double)], _ language: GameLanguage) -> CountdownTextReader.Outcome {
            CountdownTextReader.outcome(Self.stacked(lines), kind: .portal, language: language, text: GameText(language))
        }
        #expect(read([("能量塔过热故障。该能量塔将在", 1), ("03:40:08 后重置。", 0.5)], .simplifiedChinese)
                == .burnout(13_208, language: "zh-Hans"))
        // The button's timer as a clear line: no rule passes, and the clock
        // asks for the second look.
        let withTimer = Self.stacked([("能量塔过热故障。该能量塔将在", 1), ("03:40:08后重置。", 0.5), ("13d 13h", 0.5)])
        #expect(CountdownTextReader.outcome(withTimer, kind: .portal, language: .simplifiedChinese, text: chinese) == .nothing)
        #expect(CountdownTextReader.clockSeconds(withTimer) == [13_208])
        #expect(CountdownTextReader.clockSeconds(Self.stacked([("能量塔过热故障。该能量塔将在", 0.5), ("03:47:11后重置。", 0.3),
                                                               ("13d 13h", 0.3)])) == [13_631],
                "a clock below the notice floor still asks for the second look")

        #expect(read([("能量塔過熱了，該能量塔將於03:39:22", 1), ("後重新啟動。", 1)], .traditionalChinese)
                == .burnout(13_162, language: "zh-Hant"))
        for misread in ["能量塔過熱了，該能量塔將於03:39372", "能量塔過熱了，該能量塔將於日3:39:20"] {
            #expect(read([(misread, 1), ("後重新啟動。", 1)], .traditionalChinese) == .nothing, "\(misread)")
        }

        #expect(read([("ポータルがバーンアウトしました。ポ", 1), ("ータルは 03:38:57", 0.5), ("秒後にリセットされます。", 1)], .japanese)
                == .burnout(13_137, language: "ja"))
        #expect(read([("ポータルがバーンアウトしました。ポ", 1), ("ータルは 0B:38:55", 0.5), ("秒後にリセットされます。", 1)], .japanese)
                == .nothing)
        // Game text is compared as letters and digits, so a stray mark
        // before the clock is no part of it, as for the cooldown message.
        #expect(read([("ポータルがバーンアウトしました。ポ", 1), ("ータルは.03:38:55", 0.5), ("秒後にリセットされます。", 0.5)], .japanese)
                == .burnout(13_135, language: "ja"))

        #expect(read([("Portal burned out. The Portal will", 0.5), ("reset in O3:39:42.", 0.5)], .english) == .nothing,
                "a letter O for the zero is no time")
        #expect(read([("03:38:30 章州叁川副LC.13d 13h", 0.3)], .simplifiedChinese) == .nothing,
                "the Korean message read with the Chinese recognizer")
    }

    @Test("A drawn burnout banner reads with its time", arguments: [
        (GameLanguage.english, ["Portal burned out. The Portal will reset in 03:29:05."], "Helvetica", "en"),
        (.simplifiedChinese, ["能量塔过热故障。该能量塔将在", "03:29:05 后重置。"], "PingFangSC-Regular", "zh-Hans"),
    ])
    func drawnBurnout(_ sample: (GameLanguage, [String], String, String)) throws {
        let image = try CountdownDrawing.banner(sample.1, fontName: sample.2)
        #expect(try Self.readBanner(image, sample.0) == .burnout(12_545, language: sample.3))
    }
}
