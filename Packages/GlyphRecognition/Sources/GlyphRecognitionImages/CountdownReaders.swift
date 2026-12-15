import CoreGraphics
import Foundation
import GlyphRecognition
import Vision

/// The game's message banner across the middle of the screen, as it shows a
/// portal's cooldown ("Portal running hot. Cooldown in 118s"): a dark band
/// between two thin bright lines that run the whole width, its centre at
/// 41.5% of the height. English fits one line of text, Japanese two, so the
/// band is 7.6% or 10.6% of the height tall.
///
/// Pixels only, from a column sample: a candidate is never a cooldown. The
/// text read decides, and other messages in the same banner ("Portal not in
/// range") are candidates too. Gear panels have lavender borders and a light
/// body, the command notice sits higher, at 16 to 29%.
public enum CooldownBannerDetector {
    /// Where the banner's lines are looked for.
    static let searchTop = 0.33, searchBottom = 0.50
    /// Sample columns across 6 to 94% of the width, inside the corner
    /// brackets the banner draws at its ends.
    static let columns = 24
    static let columnStart = 0.06, columnEnd = 0.94
    /// A line row: nearly every column at least this bright. The lines read
    /// 112 to 191 on the long English and Japanese 1310-row recordings.
    static let brightLevel = 100
    /// Fallback floor for scaled captures where a 1-pt line splits across two
    /// output rows: on 562x1218 (iPhone 13 mini) one-line cooldown banners the
    /// bottom line reads 91 to 97 across two rows while the banner interior
    /// reads 10 to 21. Any line below `brightLevel` must also rise at least
    /// `minimumInteriorContrast` above the banner's own dark interior.
    static let fallbackBrightLevel = 75
    static let minimumInteriorContrast = 40
    static let brightColumns = 22
    /// The band between the lines: this share of samples at most this dark.
    /// The recordings' bands are 96 to 98% dark around their text.
    static let darkLevel = 70
    static let darkShare = 0.75
    /// Line spacing and centre, as fractions of the height: 0.0756 and
    /// 0.1061 apart, both centred at 0.4149, on the 1310-row recordings.
    static let minimumSpacing = 0.06, maximumSpacing = 0.15
    static let minimumCentre = 0.395, maximumCentre = 0.435

    /// A banner's lines, in frame rows: the top line's last row and the
    /// bottom line's first.
    public struct Banner: Sendable, Equatable {
        public let topLine: Int
        public let bottomLine: Int

        /// The text between the lines, inside the brackets, as a frame
        /// rectangle with its origin at the top left.
        public func textRect(width: Int) -> CGRect {
            let top = topLine + 3, bottom = bottomLine - 1
            return CGRect(x: Double(width) * columnStart, y: Double(top),
                          width: Double(width) * (columnEnd - columnStart), height: Double(max(1, bottom - top))).integral
        }
    }

    /// The banner in a `width` by `height` frame whose grey level at a
    /// pixel `luma` gives, 0 to 255.
    public static func detect(width: Int, height: Int, luma: (_ x: Int, _ y: Int) -> Int) -> Banner? {
        guard width >= columns, height >= 100 else { return nil }
        let xs = (0..<columns).map { Int(Double(width) * (columnStart + (columnEnd - columnStart)
                                                          * (Double($0) + 0.5) / Double(columns))) }
        let firstRow = Int(Double(height) * searchTop), lastRow = Int(Double(height) * searchBottom)
        let thickest = max(4, height / 250)
        let maxMisses = columns - brightColumns
        var strictRuns: [(start: Int, end: Int)] = []
        var fallbackRuns: [(start: Int, end: Int)] = []
        var strictStart: Int?
        var fallbackStart: Int?
        for y in firstRow...lastRow {
            var strictMisses = 0
            var fallbackMisses = 0
            for x in xs {
                let value = luma(x, y)
                if value < brightLevel {
                    strictMisses += 1
                    if value < fallbackBrightLevel {
                        fallbackMisses += 1
                        if fallbackMisses > maxMisses { break }
                    }
                }
            }
            let strictBright = strictMisses <= maxMisses && y < lastRow
            if strictBright {
                if strictStart == nil { strictStart = y }
            } else if let start = strictStart {
                if y - start <= thickest { strictRuns.append((start, y - 1)) }
                strictStart = nil
            }
            let fallbackBright = fallbackMisses <= maxMisses && y < lastRow
            if fallbackBright {
                if fallbackStart == nil { fallbackStart = y }
            } else if let start = fallbackStart {
                if y - start <= thickest { fallbackRuns.append((start, y - 1)) }
                fallbackStart = nil
            }
        }
        // First pass: both lines at `brightLevel`, unchanged from before.
        if let banner = matchPair(tops: strictRuns, bottoms: strictRuns, height: height, xs: xs, luma: luma,
                                  checkTopFallback: false, checkBottomFallback: false) {
            return banner
        }
        let extraFallback = fallbackRuns.filter { run in
            !strictRuns.contains { $0.start == run.start && $0.end == run.end }
        }
        guard !extraFallback.isEmpty else { return nil }
        // Fallback pass: prefer a pair anchored by a strict line over a pair
        // of two fallback lines, so a dim background line (75...99) cannot
        // displace a true strict border line. Every fallback line must satisfy
        // both `fallbackBrightLevel` and `minimumInteriorContrast` above the
        // banner's dark interior on the same `brightColumns` of `columns`.
        if let banner = matchPair(tops: strictRuns, bottoms: extraFallback, height: height, xs: xs, luma: luma,
                                  checkTopFallback: false, checkBottomFallback: true) {
            return banner
        }
        if let banner = matchPair(tops: extraFallback, bottoms: strictRuns, height: height, xs: xs, luma: luma,
                                  checkTopFallback: true, checkBottomFallback: false) {
            return banner
        }
        return matchPair(tops: extraFallback, bottoms: extraFallback, height: height, xs: xs, luma: luma,
                         checkTopFallback: true, checkBottomFallback: true)
    }

    private static func matchPair(tops: [(start: Int, end: Int)], bottoms: [(start: Int, end: Int)],
                                  height: Int, xs: [Int], luma: (Int, Int) -> Int,
                                  checkTopFallback: Bool, checkBottomFallback: Bool) -> Banner? {
        for top in tops {
            for bottom in bottoms where bottom.start > top.end {
                let spacing = Double(bottom.start - top.end) / Double(height)
                let centre = Double(top.start + bottom.end) / 2 / Double(height)
                guard (minimumSpacing...maximumSpacing).contains(spacing),
                      (minimumCentre...maximumCentre).contains(centre) else { continue }
                if checkTopFallback,
                   !meetsFallbackLine(start: top.start, end: top.end, interiorRow: top.end + 2,
                                      xs: xs, luma: luma) { continue }
                if checkBottomFallback,
                   !meetsFallbackLine(start: bottom.start, end: bottom.end, interiorRow: bottom.start - 2,
                                      xs: xs, luma: luma) { continue }
                if isDark(between: top.end, and: bottom.start, xs: xs, luma: luma) {
                    return Banner(topLine: top.end, bottomLine: bottom.start)
                }
            }
        }
        return nil
    }

    /// Requires at least `brightColumns` of `columns` to simultaneously reach
    /// `fallbackBrightLevel` and rise at least `minimumInteriorContrast` above
    /// the dark interior row two rows inside the banner.
    private static func meetsFallbackLine(start: Int, end: Int, interiorRow: Int, xs: [Int],
                                          luma: (Int, Int) -> Int) -> Bool {
        var misses = 0
        let maxMisses = columns - brightColumns
        for x in xs {
            var peak = luma(x, start)
            if end > start {
                for y in (start + 1)...end {
                    let value = luma(x, y)
                    if value > peak { peak = value }
                }
            }
            if peak < fallbackBrightLevel || peak - luma(x, interiorRow) < minimumInteriorContrast {
                misses += 1
                if misses > maxMisses { return false }
            }
        }
        return true
    }

    private static func isDark(between top: Int, and bottom: Int, xs: [Int], luma: (Int, Int) -> Int) -> Bool {
        let first = top + 2, last = bottom - 2
        guard last > first else { return false }
        let step = max(1, (last - first) / 24)
        var samples = 0, dark = 0
        for y in stride(from: first, through: last, by: step) {
            for x in xs {
                samples += 1
                if luma(x, y) <= darkLevel { dark += 1 }
            }
        }
        return Double(dark) >= Double(samples) * darkShare
    }

    /// The banner in the capture's planes, read in place: NV12's Y plane
    /// stretched from video range, or BGRA's grey.
    public static func detect(planes: FramePlanes) -> Banner? {
        let base = planes.base.assumingMemoryBound(to: UInt8.self)
        let stride = planes.bytesPerRow
        switch planes.format {
        case .nv12(let videoRange):
            return detect(width: planes.width, height: planes.height) { x, y in
                let value = Int(base[y * stride + x])
                return videoRange ? min(255, max(0, (value - 16) * 255 / 219)) : value
            }
        case .bgra:
            return detect(width: planes.width, height: planes.height) { x, y in
                let pixel = base + y * stride + x * 4
                return (77 * Int(pixel[2]) + 150 * Int(pixel[1]) + 29 * Int(pixel[0])) >> 8
            }
        }
    }

    /// The banner in a rendered frame. Only the band searched is decoded.
    public static func detect(image: CGImage) throws -> Banner? {
        let top = Int(Double(image.height) * searchTop)
        let rows = Int(Double(image.height) * searchBottom) - top + 1
        let band = try ImageDecoder.decodeColor(image, in: CGRect(x: 0, y: top, width: image.width, height: rows))
        return detect(width: image.width, height: image.height) { x, y in
            guard y >= top, y - top < rows else { return 0 }
            let pixel = band[x, y - top]
            return (77 * Int(pixel.red) + 150 * Int(pixel.green) + 29 * Int(pixel.blue)) >> 8
        }
    }
}

/// Where the drone view's move timer is read: the box above MOVE, 66.5 to
/// 86.5% of the width and 85.2 to 89.3% of the height, measured on the drone
/// recording. A narrower box cut the first digit; a wider one took in the
/// map's red lines, which read as a leading "1".
public enum DroneTimerProbe {
    public static func textRect(width: Int, height: Int) -> CGRect {
        CGRect(x: Double(width) * 0.665, y: Double(height) * 0.852,
               width: Double(width) * 0.2, height: Double(height) * 0.041).integral
    }

    /// Columns and rows of `pinkCells`' grid over the box.
    public static let gridColumns = 16, gridRows = 4

    /// The timer's pink, measured on the drone recording: red at least 150,
    /// blue at least 20 above green, green 0.36 to 0.56 of red and blue 0.55
    /// to 0.76 of it. The box's dark ground, the map's red links and its
    /// grey roads fail it.
    @inline(__always)
    public static func isPink(red: Int, green: Int, blue: Int) -> Bool {
        red >= 150 && blue - green >= 20 && 36 * red <= 100 * green && 100 * green <= 56 * red
            && 55 * red <= 100 * blue && 100 * blue <= 76 * red
    }

    /// Which cells of a `width` by `height` box hold the timer's pink: bit
    /// `row * gridColumns + column` is set when more than an eighth of the
    /// cell's pixels are pink. `pixel` gives the red, green and blue of the
    /// box's pixel at a column and row. On the drone recording a timer's text
    /// set 8 to 14 cells and an empty box at most one. A box too small for
    /// the grid has none.
    public static func pinkCells(width: Int, height: Int,
                                 pixel: (Int, Int) -> (red: UInt8, green: UInt8, blue: UInt8)) -> UInt64 {
        guard width >= gridColumns, height >= gridRows else { return 0 }
        var counts = [Int](repeating: 0, count: gridColumns * gridRows)
        for y in 0..<height {
            let row = min(gridRows - 1, y * gridRows / height) * gridColumns
            for x in 0..<width {
                let p = pixel(x, y)
                if isPink(red: Int(p.red), green: Int(p.green), blue: Int(p.blue)) {
                    counts[row + min(gridColumns - 1, x * gridColumns / width)] += 1
                }
            }
        }
        let cellArea = (width / gridColumns) * (height / gridRows)
        var cells: UInt64 = 0
        for (index, count) in counts.enumerated() where count * 8 > cellArea { cells |= 1 << UInt64(index) }
        return cells
    }

    /// `pinkCells` of a decoded box, `textRect`'s region.
    public static func pinkCells(_ pixels: ColorImage) -> UInt64 {
        pinkCells(width: pixels.width, height: pixels.height) { pixels[$0, $1] }
    }
}

/// One Vision read of a countdown the game states, in the capture's
/// language: the cooldown or burnout message in a banner's text crop, or the
/// drone timer in its box.
public enum CountdownTextReader {
    public enum Outcome: Sendable, Equatable {
        /// The seconds stated, and for a cooldown the pack whose template matched.
        case seconds(Int, language: String?)
        /// The burnout message: the seconds until the portal resets, and the
        /// pack whose template matched.
        case burnout(Int, language: String)
        /// Clear text that is no countdown: another banner message.
        case otherText
        /// Nothing clear enough to say either.
        case nothing
        /// Clear text with a digit in it that is no cooldown and does not
        /// hold the message's opening words, such as a bounty counter:
        /// normalized, so a watch can tell the same text read again.
        case textWithDigits(String)
        /// The drone timer at `0:00`: the drone may move. Read as `0:001`
        /// or `L0:001` too on the drone recording, a mark beside the digits.
        case ready
    }

    /// One line Vision read: its text, confidence and box in Vision's
    /// coordinates (origin at the bottom left).
    public typealias Line = (text: String, confidence: Double, box: CGRect)

    /// Reads `image` for `kind`: `reading`'s outcome.
    public static func read(_ image: CGImage, kind: CountdownKind, language: GameLanguage,
                            text: any GameTextMatching) throws -> Outcome {
        try reading(image, kind: kind, language: language, text: text).outcome
    }

    /// One read of `image` for `kind`, with Vision's lines from each look.
    /// The first look reads the crop as it is: `outcome` of `lines`. The
    /// banner is translucent, so what lies behind it shows through, and on a
    /// report the game's round button sat behind the message's
    /// unit over the map: "Cooldown in 42s" read as "Cooldown in 42$k". So a
    /// cooldown message whose number did not pass, though the look read
    /// digits right after its opening words, gets a second look at its
    /// lettering alone (`lettering(_:)`), which can only supply the unit
    /// (`secondLook`).
    ///
    /// The burnout message stays up longer over the same map, and on a
    /// session a round button behind its right end added a
    /// stray "s" to its first line, and the button's grey timer ("13d 13h")
    /// a line of its own: 8 of 9 reads matched no rule. So a read that is no
    /// cooldown or burnout, but holds a clock as the burnout message states
    /// its time, gets the same second look (`burnoutSecondLook`), which can
    /// only confirm a time the first look read. Nothing else gets a second
    /// look.
    public static func reading(_ image: CGImage, kind: CountdownKind, language: GameLanguage,
                               text: any GameTextMatching) throws
        -> (outcome: Outcome, lines: [Line], letteringLines: [Line]?) {
        let first = try lines(image, kind: kind, language: language)
        let plain = outcome(first, kind: kind, language: language, text: text)
        guard kind == .portal else { return (plain, first, nil) }
        if plain == .nothing, let digits = digitsAfterOpening(first, language: language) {
            let second = try lines(lettering(image), kind: kind, language: language)
            return (secondLook(second, digits: digits, language: language, text: text), first, second)
        }
        let clocks = clockSeconds(first)
        guard plain == .nothing || isTextWithDigits(plain), !clocks.isEmpty else { return (plain, first, nil) }
        let second = try lines(lettering(image), kind: kind, language: language)
        return (burnoutSecondLook(second, clocks: clocks, language: language, text: text) ?? plain, first, second)
    }

    private static func isTextWithDigits(_ outcome: Outcome) -> Bool {
        if case .textWithDigits = outcome { return true }
        return false
    }

    /// Vision's lines in `image`, read accurately in `language`.
    public static func lines(_ image: CGImage, kind: CountdownKind, language: GameLanguage) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = language.recognitionLanguages
        try TextReadProbe.measure(kind == .drone ? .droneTimer : .cooldownBanner) {
            try VNImageRequestHandler(cgImage: image).perform([request])
        }
        return (request.results ?? []).compactMap { observation -> Line? in
            observation.topCandidates(1).first.map { ($0.string, Double($0.confidence), observation.boundingBox) }
        }
    }

    /// The decision on Vision's lines. Lines below the language's notice
    /// floor are left out; the rest are joined top to bottom, as a Japanese
    /// message breaks over two, then tried one by one.
    public static func outcome(_ lines: [Line], kind: CountdownKind,
                        language: GameLanguage, text: any GameTextMatching) -> Outcome {
        let (ordered, clear) = clearLines(lines, language: language)
        switch kind {
        case .portal, .burnout:
            // The burnout message breaks over two lines in Simplified Chinese.
            for candidate in (clear.count > 1 ? [clear.joined(separator: " ")] : []) + clear {
                if let found = text.cooldown(candidate) { return .seconds(found.seconds, language: found.language) }
                if let found = text.burnout(candidate) { return .burnout(found.seconds, language: found.language) }
            }
            // Every line clear, none a cooldown and no digit in any: another
            // message. A digit may be a misread number ("Cooldown in 1345"
            // for "134s"), worth another read. Text with a digit that does
            // not hold the message's opening words is handed back, so the
            // same text read twice can stop the banner's reads.
            let readable = clear.contains { GameText.normalized($0).count >= 3 }
            let digits = clear.contains { $0.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) } }
            guard readable, clear.count == ordered.count else { return .nothing }
            guard digits else { return .otherText }
            let key = GameText.normalized(clear.joined(separator: " "))
            return holdsCooldownOpening(key, language: language) ? .nothing : .textWithDigits(key)
        case .drone:
            for line in clear {
                if let seconds = text.droneTimerSeconds(line) { return .seconds(seconds, language: nil) }
            }
            return clear.contains(where: showsDroneReady) ? .ready : .nothing
        }
    }

    /// Whether a clear line the drone timer rule refused is the timer at
    /// `0:00`: a colon, and ASCII digits that begin `000`. A countdown's
    /// digits never do, since the rule reads `0:01` and up.
    static func showsDroneReady(_ line: String) -> Bool {
        let digits = line.unicodeScalars.filter { ("0"..."9").contains($0) }
        return line.contains(":") && digits.count >= 3 && digits.prefix(3).allSatisfy { $0 == "0" }
    }

    /// Whether normalized `key` holds the cooldown or burnout message's text
    /// before its number, in any of `language`'s packs: the message with a
    /// misread number or time, not another message. Both engines take their
    /// templates from these packs, so the Swift table answers for either.
    static func holdsCooldownOpening(_ key: String, language: GameLanguage) -> Bool {
        GameText(language).tables.contains { table in
            [table.cooldownPrefix, table.burnoutPrefix].contains { !$0.isEmpty && key.contains($0) }
        }
    }

    /// `lines` top to bottom, and the text of those at or above the
    /// language's notice floor.
    private static func clearLines(_ lines: [Line], language: GameLanguage) -> (ordered: [Line], clear: [String]) {
        let floor = language.confidence.notice
        let ordered = lines.sorted { ($0.box.midY, -$0.box.minX) > ($1.box.midY, -$1.box.minX) }
        return (ordered, ordered.filter { $0.confidence >= floor }.map(\.text))
    }

    /// The digits a look read right after the cooldown message's opening
    /// words, in ASCII: "42" in "Portal running hot. Cooldown in 42$k", "935"
    /// in "… Cooldown in 935". Each clear line is tried alone, then all of
    /// them joined top to bottom, as a Japanese message breaks over two: in
    /// the join, the button's timer read as a line below the message ("5d
    /// 18h") would add its digits to the message's. Nil without the opening,
    /// or without a digit right after it.
    static func digitsAfterOpening(_ lines: [Line], language: GameLanguage) -> String? {
        let clear = clearLines(lines, language: language).clear
        for candidate in clear + (clear.count > 1 ? [clear.joined(separator: " ")] : []) {
            let key = GameText.normalized(candidate)
            for table in GameText(language).tables where !table.cooldownPrefix.isEmpty {
                guard let opening = key.range(of: table.cooldownPrefix) else { continue }
                let digits = key[opening.upperBound...].prefix { GameText.digitValue($0) != nil }
                    .compactMap(GameText.digitValue).map(String.init).joined()
                if !digits.isEmpty { return digits }
            }
        }
        return nil
    }

    /// The second look's outcome, from Vision's lines on the lettering: its
    /// seconds when they read as the message, with the unit right after the
    /// number as the template asks, and the number is exactly `digits`, the
    /// digits the first look read after the opening. The second look only
    /// confirms that the unit follows the first look's number; it never
    /// supplies a number of its own: on the long English recording's banner
    /// frames the lettering alone read a clear "56s" as 55 once. A first look
    /// that read the unit as a digit ("Cooldown in 935" for "93s") is not
    /// taken: the number could be 93 or 935, and the banner's next read
    /// usually reads it whole. Anything else is nothing.
    static func secondLook(_ lines: [Line], digits: String, language: GameLanguage,
                           text: any GameTextMatching) -> Outcome {
        guard case .seconds(let seconds, let code) = outcome(lines, kind: .portal, language: language, text: text)
        else { return .nothing }
        return digits == String(seconds) ? .seconds(seconds, language: code) : .nothing
    }

    /// The seconds of every clock in the lines, as the burnout rule reads a
    /// time, whatever the line's confidence: on the session's
    /// Simplified Chinese reads the line with the time came at 0.3, below the
    /// notice floor, beside the button's timer. It only asks for the second
    /// look and bounds its time; the message must read clear there.
    static func clockSeconds(_ lines: [Line]) -> Set<Int> {
        Set(lines.flatMap { GameText.clockSeconds(in: $0.text) })
    }

    /// The burnout second look's outcome, from Vision's lines on the
    /// lettering: the burnout when they read as the message and its time is
    /// one of `clocks`, the times the first look read. The lettering alone
    /// misread digits on the cooldown recordings, so it never supplies a
    /// time of its own. Nil otherwise, and the first look's outcome stands.
    static func burnoutSecondLook(_ lines: [Line], clocks: Set<Int>, language: GameLanguage,
                                  text: any GameTextMatching) -> Outcome? {
        guard case .burnout(let seconds, let code) = outcome(lines, kind: .portal, language: language, text: text),
              clocks.contains(seconds) else { return nil }
        return .burnout(seconds, language: code)
    }

    /// The banner's lettering alone, dark on white. The game draws every
    /// banner message in one pink, about (140 to 200, 50, 90) on the
    /// recordings and the report, while what shows through the translucent
    /// band has red at most a little above green: the band itself (14, 23,
    /// 64), the round button's glyph and timer (55, 53, 77), the map's blue
    /// links. Each pixel's red above its green, doubled, is its ink. On the
    /// 258 English frames doubling read best: 1.5 and 3 times misread a
    /// digit on 2 and 5 frames where the crop as it is read right, doubling
    /// on 1. The lettering is not a replacement for the crop: alone it read
    /// 55 of 141 Japanese banner frames without their number, and a white
    /// bounty counter not at all.
    static func lettering(_ image: CGImage) throws -> CGImage {
        let pixels = try ImageDecoder.decodeColor(image, in: CGRect(x: 0, y: 0, width: image.width,
                                                                     height: image.height))
        var ink = [UInt8](repeating: 255, count: pixels.width * pixels.height)
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let pixel = pixels[x, y]
                ink[y * pixels.width + x] = UInt8(255 - min(255, max(0, 2 * (Int(pixel.red) - Int(pixel.green)))))
            }
        }
        guard let provider = CGDataProvider(data: Data(ink) as CFData),
              let lettering = CGImage(width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                                      bitsPerPixel: 8, bytesPerRow: pixels.width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false,
                                      intent: .defaultIntent)
        else { throw ImageDecoder.DecodeError.cannotCreateContext }
        return lettering
    }
}
