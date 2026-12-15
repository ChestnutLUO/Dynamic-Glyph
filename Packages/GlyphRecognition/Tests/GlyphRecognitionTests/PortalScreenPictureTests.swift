import CoreGraphics
import CoreImage
import CoreText
import Foundation
import Testing
@testable import GlyphRecognition
@testable import GlyphRecognitionImages

@Suite("A kept portal screen picture reads as its frame")
struct PortalScreenPictureTests {
    /// A synthetic portal screen at a capture's size: four pairs of
    /// Resistance bars, a level label beside each bar, one of them in L1's
    /// yellow, and a badge in L8's hue. No names: the screen's other text is
    /// never read.
    static func portalScreen(width: Int = 603, height: Int = 1311) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        /// Fills a rectangle given in frame coordinates, top row first.
        func fill(_ x: Int, _ top: Int, _ w: Int, _ h: Int, _ colour: (CGFloat, CGFloat, CGFloat)) {
            context.setFillColor(red: colour.0 / 255, green: colour.1 / 255, blue: colour.2 / 255, alpha: 1)
            context.fill(CGRect(x: x, y: height - top - h, width: w, height: h))
        }
        func label(_ text: String, x: Int, top: Int, _ colour: (CGFloat, CGFloat, CGFloat)) {
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 22, nil)
            let colour = CGColor(red: colour.0 / 255, green: colour.1 / 255, blue: colour.2 / 255, alpha: 1)
            let string = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour])
            context.textPosition = CGPoint(x: x, y: height - top - 22)
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        fill(0, 0, width, height, (12, 14, 20))
        let white: (CGFloat, CGFloat, CGFloat) = (235, 235, 235)
        let levels = [("L8", "L7"), ("L6", "L8"), ("L1", "L5"), ("L7", "L6")]
        for (index, top) in [420, 540, 660, 780].enumerated() {
            fill(28, top, 12, 60, (40, 120, 220))
            fill(width - 44, top, 12, 60, (40, 120, 220))
            let (left, right) = levels[index]
            label(left, x: 70, top: top + 18, left == "L1" ? (235, 205, 30) : white)
            label(right, x: width - 120, top: top + 18, white)
        }
        let badge = PortalScreenReader.badgeRect(width: width, height: height)
        fill(Int(badge.minX) + 4, Int(badge.minY) + 4, Int(badge.width) - 8, Int(badge.height) - 8, (110, 40, 230))
        return try #require(context.makeImage())
    }

    func fixture(_ name: String) throws -> CGImage {
        let data = try Data(contentsOf: ReferenceData.fixturesDirectory.appendingPathComponent("PortalLevel/\(name).png"))
        return try #require(ImageDecoder.cgImage(from: data))
    }

    @Test("Labels, the L1 yellow, the badge and the faction read the same from the picture as from the frame")
    func syntheticScreen() throws {
        let reader = PortalScreenReader()
        let frame = try Self.portalScreen()
        let whole = try reader.read(frame, sourceTime: 3.5)
        // The screen must give the reader something to read, or the two
        // reads agree only because both are empty.
        #expect(whole.resonators.count >= 4)
        #expect(whole.resonators.contains(1))
        #expect(whole.faction == .resistance)
        #expect(whole.badgeHue != nil)
        let picture = try #require(reader.picture(of: frame, sourceTime: 3.5))
        #expect(try reader.read(picture) == whole)
    }

    @Test("A Core Image render, as capture makes, gives a picture that reads as the render")
    func coreImageRender() throws {
        let reader = PortalScreenReader()
        let context = CIContext(options: [.useSoftwareRenderer: false])
        let input = CIImage(cgImage: try Self.portalScreen())
        // Its bytes run past its last row, padded to a page.
        let frame = try #require(context.createCGImage(input, from: input.extent))
        let whole = try reader.read(frame, sourceTime: 2)
        #expect(whole.resonators.count >= 4)
        let picture = try #require(reader.picture(of: frame, sourceTime: 2))
        #expect(try reader.read(picture) == whole)
    }

    @Test("Recorded screens' badge and faction read the same from the picture",
          arguments: ["portal-l5", "portal-l6", "portal-l8", "enlightened-a", "machina-a"])
    func recordedScreens(_ name: String) throws {
        let reader = PortalScreenReader()
        let frame = try fixture(name)
        let whole = try reader.read(frame, sourceTime: 1)
        #expect(whole.faction != nil)
        let picture = try #require(reader.picture(of: frame, sourceTime: 1))
        #expect(try reader.read(picture) == whole)
    }

    @Test("A picture holds about a third of the frame, in pixels of its own")
    func memory() throws {
        let reader = PortalScreenReader()
        let frame = try Self.portalScreen()
        let picture = try #require(reader.picture(of: frame, sourceTime: 0))
        let frameBytes = frame.bytesPerRow * frame.height
        let bounds = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
        let margin = CGFloat(PortalScreenReader.columnMargin)
        let kept = PortalScreenReader.labelRects(width: frame.width, height: frame.height)
            .map { $0.insetBy(dx: -margin, dy: -margin).intersection(bounds) }
            + [PortalScreenReader.badgeRect(width: frame.width, height: frame.height)]
        #expect(picture.byteCount == kept.reduce(0) { $0 + Int($1.width) * Int($1.height) * 4 })
        // Under 1 MB at a capture's 603 by 1311, against 3.2 MB for the frame.
        #expect(picture.byteCount < 1_000_000)
        #expect(picture.byteCount * 3 < frameBytes)
        for region in picture.columns + [picture.badge] {
            #expect(region.image.width == Int(region.rect.width) && region.image.height == Int(region.rect.height))
            #expect(region.image.bytesPerRow == region.image.width * 4)
        }
    }
}
