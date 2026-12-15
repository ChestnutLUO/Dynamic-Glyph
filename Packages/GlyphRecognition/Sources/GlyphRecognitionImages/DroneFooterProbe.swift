import CoreGraphics
import Foundation
import GlyphRecognition

/// The drone view's footer: a short yellow label ("DRONE FOOTAGE", or its
/// translation) centred in a dark tab at the bottom of the screen.
///
/// Pixels only. A candidate is never a drone verdict: a text read checks the
/// phrase, unless these same footer pixels were already read as one.
public enum DroneFooterProbe {
    /// The centre of the bottom strip, where the label sits: 60% of the
    /// width, the bottom 4.5% of the frame above the last 1%. The field
    /// recording's English label spans 33-67% of the width; the other
    /// languages' labels are no longer.
    public static func textRect(width: Int, height: Int) -> CGRect {
        CGRect(x: Double(width) * 0.2, y: Double(height) * 0.945,
               width: Double(width) * 0.6, height: Double(height) * 0.045).integral
    }

    /// `textRect`'s pixels in a whole frame, as `candidate` takes them.
    public static func textPixels(in image: CGImage) throws -> ColorImage {
        try ImageDecoder.decodeColor(image, in: textRect(width: image.width, height: image.height))
    }

    /// The same pixels from `region`, `textRect`'s region of a `frameWidth`
    /// by `frameHeight` frame rendered on its own. A region of another size
    /// is not that rectangle, and throws.
    public static func textPixels(region: CGImage, frameWidth: Int, frameHeight: Int) throws -> ColorImage {
        let rect = textRect(width: frameWidth, height: frameHeight)
        guard region.width == Int(rect.width), region.height == Int(rect.height) else {
            throw ImageDecoder.DecodeError.unreadableImage
        }
        return try ImageDecoder.decodeColor(region, in: CGRect(x: 0, y: 0, width: region.width, height: region.height))
    }

    /// Rows handed to the text read at most. A full-resolution frame's crop
    /// is scaled down to this; a broadcast's ~1310-row frame gives ~59 rows
    /// and is read as it is.
    public static let maximumReadHeight = 64

    /// Signature grid: columns and rows of yellow cells over `textRect`.
    static let gridColumns = 32, gridRows = 8
    /// Differing cells still counted as the same footer: a few cells of
    /// scaling noise, far fewer than any other label's.
    static let signatureTolerance = 10

    public struct Candidate: Sendable, Equatable {
        public let yellow: Int
        /// Which cells of the label hold yellow, to recognize a footer
        /// already read.
        public let signature: [UInt8]
    }

    @inline(__always)
    static func isYellow(_ p: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
        p.red > 130 && p.green > 100 && Double(p.blue) < Double(p.green) * 0.7
    }

    /// `pixels` is `textRect`'s region. Yellow lettering centred in the
    /// region, neither too little nor a solid bar: about 700 of 361×59
    /// pixels in the field recording, 19% of the box around them.
    public static func candidate(_ pixels: ColorImage) -> Candidate? {
        let w = pixels.width, h = pixels.height
        var yellow = 0, left = w, right = -1, top = h, bottom = -1
        var cells = [Int](repeating: 0, count: gridColumns * gridRows)
        for y in 0..<h {
            let row = min(gridRows - 1, y * gridRows / h)
            for x in 0..<w where isYellow(pixels[x, y]) {
                yellow += 1
                left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
                cells[row * gridColumns + min(gridColumns - 1, x * gridColumns / w)] += 1
            }
        }
        // As much yellow as the old full-strip test asked for (a third of
        // the frame's width, which is 60% of this region's).
        guard yellow * 9 > w * 5, right >= left else { return nil }
        let span = right - left + 1, rows = bottom - top + 1
        // A centred label, not a bar across the strip or a corner's colour.
        guard abs(left + right + 1 - w) <= w / 8, span * 20 <= w * 17,
              yellow * 5 <= span * rows * 3 else { return nil }
        let cellArea = max(1, (w / gridColumns) * (h / gridRows))
        let signature = cells.map { $0 * 8 > cellArea ? UInt8(1) : 0 }
        return Candidate(yellow: yellow, signature: signature)
    }

    /// Whether `pixels` (`textRect`'s region) may show the drone footer's
    /// label: as much yellow as `candidate` asks for, within the middle 60%
    /// of the region's columns (32 to 68% of the frame's width), where every
    /// language's label sits. Yellow elsewhere doesn't count against it. The
    /// drone's own yellow marker can sit beside the label, inside the region,
    /// and `candidate` then refuses the label as off-centre (the drone
    /// recording from 2.3 s on). Not a drone verdict: the drone view watch
    /// takes it as a sighting, and a footer read decides.
    public static func showsLabel(_ pixels: ColorImage) -> Bool {
        let w = pixels.width, h = pixels.height
        let left = w / 5, right = w - w / 5
        var yellow = 0
        for y in 0..<h {
            for x in left..<right where isYellow(pixels[x, y]) { yellow += 1 }
        }
        // A solid yellow block is not lettering.
        return yellow * 9 > w * 5 && yellow * 5 <= (right - left) * h * 3
    }

    /// The same footer's pixels as a read already confirmed.
    public static func matches(_ signature: [UInt8], _ known: [UInt8]) -> Bool {
        signature.count == known.count
            && zip(signature, known).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) } <= signatureTolerance
    }

    /// The label's region as its own small image, scaled to at most
    /// `maximumReadHeight` rows: a plain crop would keep the whole frame
    /// alive while it waits for its read.
    public static func readCrop(_ image: CGImage) -> CGImage? {
        let rect = textRect(width: image.width, height: image.height)
        guard let cropped = image.cropping(to: rect) else { return nil }
        return readCrop(region: cropped)
    }

    /// `readCrop` of a region already cut to `textRect`, such as one
    /// rendered on its own: scaled the same way, with no crop.
    public static func readCrop(region cropped: CGImage) -> CGImage? {
        let scale = min(1, Double(maximumReadHeight) / Double(cropped.height))
        let width = max(1, Int((Double(cropped.width) * scale).rounded()))
        let height = max(1, Int((Double(cropped.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue) else { return cropped }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? cropped
    }
}
