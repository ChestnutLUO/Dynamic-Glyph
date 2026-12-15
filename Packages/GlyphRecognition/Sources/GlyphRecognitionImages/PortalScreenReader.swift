import CoreGraphics
import Foundation
import Vision
import GlyphRecognition

/// What `PortalScreenReader` reads of one frame, kept so that it can be read
/// later (the `lazyPortalLevel` cut): the two label columns and the level
/// badge, each copied with pixels of its own, so that holding a picture holds
/// nothing else of the frame. The bars the faction is read from lie inside
/// the columns. Reading a picture gives the evidence reading its frame would
/// have given (`PortalScreenReader.read(_:)`).
public struct PortalScreenPicture: Sendable {
    /// The frame's presentation time: the evidence's source time.
    public let sourceTime: Double
    public let frameWidth: Int
    public let frameHeight: Int
    /// The left and right label columns, each with a margin of
    /// `PortalScreenReader.columnMargin` around the rectangle OCR reads,
    /// and where each sits in the frame.
    let columns: [KeptRegion]
    /// The badge's rectangle, exactly.
    let badge: KeptRegion

    struct KeptRegion: Sendable {
        let rect: CGRect
        let image: CGImage
    }

    /// The memory the picture's pixels take.
    public var byteCount: Int {
        (columns + [badge]).reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
    }
}

/// Reads the portal screen's resonator levels and level badge. Only the two
/// label columns go to OCR; the portal's name and address above them never do.
public struct PortalScreenReader: Sendable {
    /// The labels' parser: the Swift `PortalScreenParser`, or a logic arm's
    /// (`RecognitionLogicSet.portalScreenParser`).
    private let parser: any PortalScreenParsing

    public init(parser: any PortalScreenParsing = PortalScreenParser()) { self.parser = parser }

    /// The rectangles OCR reads, left column first: the labels sit beside the
    /// bars, the agent names under them.
    public static func labelRects(width: Int, height: Int) -> [CGRect] {
        let width = Double(width), height = Double(height)
        return [(0.0, 0.34), (0.66, 1.0)].map { x0, x1 in
            CGRect(x: x0 * width, y: 0.28 * height, width: (x1 - x0) * width, height: 0.42 * height).integral
        }
    }

    /// The level badge's rectangle.
    public static func badgeRect(width: Int, height: Int) -> CGRect {
        let width = Double(width), height = Double(height)
        return CGRect(x: 0.02 * width, y: 0.095 * height, width: 0.12 * width, height: 0.055 * height).integral
    }

    /// Pixels a picture keeps around each label column. The box Vision gives
    /// a label's L, where the label's colour is sampled, can reach a little
    /// past the rectangle it read; with the margin those pixels are the
    /// frame's, as they are when the whole frame is read.
    public static let columnMargin = 8

    /// The rectangles a picture keeps of a frame `width` by `height`: the
    /// two label columns with their margins, inside the frame, then the
    /// badge. A caller that tells whether they changed looks at these.
    public static func keptRects(width: Int, height: Int) -> [CGRect] {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let margin = CGFloat(columnMargin)
        return labelRects(width: width, height: height).map { $0.insetBy(dx: -margin, dy: -margin).intersection(bounds) }
            + [badgeRect(width: width, height: height)]
    }

    /// Decodes only the detector's band: this runs on every frame.
    public func isCandidate(_ image: CGImage) throws -> Bool {
        try faction(image) != nil
    }

    /// The faction of a portal screen's resonator bars, or nil on any other
    /// screen.
    public func faction(_ image: CGImage) throws -> PortalFaction? {
        let band = PortalScreenDetector.band(frameHeight: image.height)
        let pixels = try ImageDecoder.decodeColor(image, in: CGRect(x: 0, y: band.lowerBound,
                                                                     width: image.width, height: band.count))
        return PortalScreenDetector().faction(pixels, frameHeight: image.height, bandTop: band.lowerBound)
    }

    public func read(_ image: CGImage, sourceTime: Double) throws -> PortalScreenEvidence {
        let columns = Self.labelRects(width: image.width, height: image.height).compactMap { rect in
            image.cropping(to: rect).map { (rect: rect, crop: $0) }
        }
        return try read(columns: columns, width: image.width, height: image.height, sourceTime: sourceTime,
                        decode: { try ImageDecoder.decodeColor(image, in: $0) },
                        badgeHue: { try badgeHue(in: image) }, faction: { try faction(image) })
    }

    /// The pixels `read(_:sourceTime:)` reads in `image`, kept apart from
    /// it: the rows are copied from the image's own bytes, which hold its
    /// first row first (a Core Image render's are padded to a page at the
    /// end). Nil when its pixels can't be copied as they are.
    public func picture(of image: CGImage, sourceTime: Double) -> PortalScreenPicture? {
        let width = image.width, height = image.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard image.bitsPerPixel > 0, image.bitsPerPixel % 8 == 0, let space = image.colorSpace,
              let data = image.dataProvider?.data, let base = CFDataGetBytePtr(data) else { return nil }
        let length = CFDataGetLength(data), bytesPerPixel = image.bitsPerPixel / 8, stride = image.bytesPerRow
        func copy(_ rect: CGRect) -> PortalScreenPicture.KeptRegion? {
            let rect = rect.integral.intersection(bounds)
            guard !rect.isEmpty else { return nil }
            let x = Int(rect.minX), y = Int(rect.minY), columns = Int(rect.width), rows = Int(rect.height)
            let rowBytes = columns * bytesPerPixel
            guard (y + rows - 1) * stride + (x + columns) * bytesPerPixel <= length else { return nil }
            var bytes = Data(count: rowBytes * rows)
            bytes.withUnsafeMutableBytes { destination in
                guard let target = destination.baseAddress else { return }
                for row in 0..<rows {
                    memcpy(target + row * rowBytes, base + (y + row) * stride + x * bytesPerPixel, rowBytes)
                }
            }
            guard let provider = CGDataProvider(data: bytes as CFData),
                  let copied = CGImage(width: columns, height: rows, bitsPerComponent: image.bitsPerComponent,
                                       bitsPerPixel: image.bitsPerPixel, bytesPerRow: rowBytes, space: space,
                                       bitmapInfo: image.bitmapInfo, provider: provider, decode: image.decode,
                                       shouldInterpolate: image.shouldInterpolate,
                                       intent: image.renderingIntent) else { return nil }
            return .init(rect: rect, image: copied)
        }
        var regions: [PortalScreenPicture.KeptRegion] = []
        for rect in Self.keptRects(width: width, height: height) {
            guard let region = copy(rect) else { return nil }
            regions.append(region)
        }
        guard let badge = regions.popLast() else { return nil }
        return PortalScreenPicture(sourceTime: sourceTime, frameWidth: width, frameHeight: height,
                                   columns: regions, badge: badge)
    }

    /// The evidence `read(_:sourceTime:)` gives for the frame the picture
    /// was kept from, at its source time.
    public func read(_ picture: PortalScreenPicture) throws -> PortalScreenEvidence {
        let width = picture.frameWidth, height = picture.frameHeight
        /// The kept column holding `rect` of the frame, and that rectangle in
        /// the column's own coordinates.
        func column(holding rect: CGRect) -> (image: CGImage, local: CGRect)? {
            guard let kept = picture.columns.first(where: { $0.rect.contains(rect) }) else { return nil }
            return (kept.image, rect.offsetBy(dx: -kept.rect.minX, dy: -kept.rect.minY))
        }
        let columns = Self.labelRects(width: width, height: height).compactMap { rect in
            column(holding: rect).flatMap { $0.image.cropping(to: $0.local) }.map { (rect: rect, crop: $0) }
        }
        let badge = picture.badge.image
        return try read(columns: columns, width: width, height: height, sourceTime: picture.sourceTime,
                        decode: { rect in
                            // A character box past the kept margin reads the
                            // pixels the column has, as decoding a frame
                            // reads only those inside it.
                            guard let kept = picture.columns.first(where: { $0.rect.intersects(rect) }) else {
                                throw ImageDecoder.DecodeError.unreadableImage
                            }
                            return try ImageDecoder.decodeColor(
                                kept.image, in: rect.offsetBy(dx: -kept.rect.minX, dy: -kept.rect.minY))
                        },
                        badgeHue: {
                            badgeHue(pixels: try ImageDecoder.decodeColor(
                                badge, in: CGRect(x: 0, y: 0, width: badge.width, height: badge.height)),
                                     frameWidth: width)
                        },
                        faction: { try faction(of: picture) })
    }

    /// OCR of the label columns, then the parser. `decode` gives a rectangle
    /// of the frame's colours; `badgeHue` and `faction` read the badge and
    /// the bars.
    private func read(columns: [(rect: CGRect, crop: CGImage)], width: Int, height: Int, sourceTime: Double,
                      decode: (CGRect) throws -> ColorImage, badgeHue: () throws -> Double?,
                      faction: () throws -> PortalFaction?) throws -> PortalScreenEvidence {
        let frameWidth = Double(width), frameHeight = Double(height)
        var lines: [ResultTextLine] = []
        var yellowLabels: Set<Int> = []
        for (rect, crop) in columns {
            // The labels are small at 562 px; enlarge the pixels, not the
            // coordinates, as the gear reader does.
            guard let canvas = CGContext(data: nil, width: crop.width * 2, height: crop.height * 2,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ImageDecoder.DecodeError.cannotCreateContext }
            canvas.interpolationQuality = .high
            canvas.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width * 2, height: crop.height * 2))
            guard let enlarged = canvas.makeImage() else { throw ImageDecoder.DecodeError.cannotCreateContext }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            try TextReadProbe.measure(.portalScreen) {
                try VNImageRequestHandler(cgImage: enlarged).perform([request])
            }
            for observation in request.results ?? [] {
                guard let best = observation.topCandidates(1).first else { continue }
                if type(of: parser).isLevelOneYellow(hues: try labelHues(best, in: rect, decode: decode)) {
                    yellowLabels.insert(lines.count)
                }
                let box = observation.boundingBox
                lines.append(ResultTextLine(text: best.string, confidence: Double(best.confidence),
                    x: (rect.minX + box.minX * rect.width) / frameWidth,
                    y: (rect.minY + (1 - box.maxY) * rect.height) / frameHeight,
                    width: box.width * rect.width / frameWidth, height: box.height * rect.height / frameHeight))
            }
        }
        return parser.read(lines: lines, badgeHue: try badgeHue(), at: sourceTime,
                           faction: try faction(), yellowLabels: yellowLabels)
    }

    /// The bars' faction from a picture's columns, through the detector's
    /// band as `faction(_:)` decodes it from a whole frame. The bars and the
    /// columns the detector samples lie inside the kept columns; the rest of
    /// the band, which it never samples, is left black.
    private func faction(of picture: PortalScreenPicture) throws -> PortalFaction? {
        let width = picture.frameWidth, band = PortalScreenDetector.band(frameHeight: picture.frameHeight)
        var pixels = [UInt8](repeating: 0, count: width * band.count * 3)
        for column in picture.columns {
            let rect = column.rect
            let rows = max(band.lowerBound, Int(rect.minY))..<min(band.upperBound, Int(rect.maxY))
            guard !rows.isEmpty else { continue }
            let decoded = try ImageDecoder.decodeColor(column.image, in: CGRect(
                x: 0, y: rows.lowerBound - Int(rect.minY), width: column.image.width, height: rows.count))
            let rowBytes = decoded.width * 3
            for row in 0..<decoded.height {
                let target = ((rows.lowerBound - band.lowerBound + row) * width + Int(rect.minX)) * 3
                pixels.replaceSubrange(target..<(target + rowBytes),
                                       with: decoded.pixels[(row * rowBytes)..<((row + 1) * rowBytes)])
            }
        }
        let image = try ColorImage(width: width, height: band.count, pixels: pixels)
        return PortalScreenDetector().faction(image, frameHeight: picture.frameHeight, bandTop: band.lowerBound)
    }

    /// Hues of the strongly coloured pixels in the character that stands for
    /// a label's L: an L-like letter, or a two-digit word's 1, before the
    /// digit. Empty when the line has no such character. `decode` gives a
    /// rectangle of the frame's colours.
    func labelHues(_ text: VNRecognizedText, in rect: CGRect,
                   decode: (CGRect) throws -> ColorImage) throws -> [Double] {
        let characters = Array(text.string)
        guard let index = characters.indices.first(where: { index in
            index + 1 < characters.count && "LlI|1".contains(characters[index]) && characters[index + 1].isNumber
        }) else { return [] }
        let start = text.string.index(text.string.startIndex, offsetBy: index)
        guard let box = try text.boundingBox(for: start..<text.string.index(after: start))?.boundingBox else { return [] }
        let character = CGRect(x: rect.minX + box.minX * rect.width, y: rect.minY + (1 - box.maxY) * rect.height,
                               width: box.width * rect.width, height: box.height * rect.height).integral
        guard character.width >= 1, character.height >= 1 else { return [] }
        let pixels = try decode(character)
        var hues: [Double] = []
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let p = pixels[x, y]
                let r = Double(p.red) / 255, g = Double(p.green) / 255, b = Double(p.blue) / 255
                let high = max(r, g, b), spread = high - min(r, g, b)
                guard high > 0.45, spread / high > 0.45 else { continue }
                var hue: Double
                if high == r { hue = 60 * ((g - b) / spread).truncatingRemainder(dividingBy: 6) }
                else if high == g { hue = 60 * ((b - r) / spread + 2) }
                else { hue = 60 * ((r - g) / spread + 4) }
                if hue < 0 { hue += 360 }
                hues.append(hue)
            }
        }
        return hues
    }

    /// The badge's mean hue, from its saturated pixels. Nil while it is still
    /// fading in: fewer than 100 such pixels at 562 px wide.
    public func badgeHue(in image: CGImage) throws -> Double? {
        let rect = Self.badgeRect(width: image.width, height: image.height)
        return badgeHue(pixels: try ImageDecoder.decodeColor(image, in: rect), frameWidth: image.width)
    }

    /// The badge's hue from its pixels, in a frame `frameWidth` wide.
    private func badgeHue(pixels: ColorImage, frameWidth: Int) -> Double? {
        var red = 0.0, green = 0.0, blue = 0.0, count = 0
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let p = pixels[x, y]
                let r = Double(p.red) / 255, g = Double(p.green) / 255, b = Double(p.blue) / 255
                let high = max(r, g, b), low = min(r, g, b)
                guard high > 0.45, high > 0, (high - low) / high > 0.5 else { continue }
                red += r; green += g; blue += b; count += 1
            }
        }
        let scale = Double(frameWidth) / 562
        guard Double(count) >= 100 * scale * scale else { return nil }
        return Self.hue(red: red / Double(count), green: green / Double(count), blue: blue / Double(count))
    }

    static func hue(red r: Double, green g: Double, blue b: Double) -> Double? {
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        guard delta > 0 else { return nil }
        var hue: Double
        if high == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
        else if high == g { hue = (b - r) / delta + 2 }
        else { hue = (r - g) / delta + 4 }
        hue *= 60
        return hue < 0 ? hue + 360 : hue
    }
}
