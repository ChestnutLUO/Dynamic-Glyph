import CoreGraphics
import CoreVideo
import Testing
import GlyphRecognition
import GlyphRecognitionCxx
import GlyphRecognitionImages

/// The drone view watch looks at the timer box's pink cells on every look
/// at the drone view, from the capture's planes; these hold the grid to the
/// timer drawn in the game's pink, and the planes in every format the
/// capture delivers to the drawing.
@Suite("Drone timer pink cells")
struct DroneTimerPlanesTests {
    static func cells(_ image: CGImage) throws -> UInt64 {
        DroneTimerProbe.pinkCells(try ImageDecoder.decodeColor(
            image, in: DroneTimerProbe.textRect(width: image.width, height: image.height)))
    }

    @Test("A drawn timer sets cells and an empty box none; the box's ground, the map's red and its grey are not pink")
    func grid() throws {
        let timer = try Self.cells(CountdownDrawing.timer("59:58"))
        #expect(timer.nonzeroBitCount >= 8, "\(timer.nonzeroBitCount) cells")
        let zero = try Self.cells(CountdownDrawing.timer("0:00"))
        #expect(zero.nonzeroBitCount >= 6, "\(zero.nonzeroBitCount) cells")
        #expect(try Self.cells(CountdownDrawing.timer("")) == 0)

        #expect(DroneTimerProbe.isPink(red: 218, green: 105, blue: 132), "the recording's median")
        #expect(!DroneTimerProbe.isPink(red: 20, green: 20, blue: 26), "the box's ground")
        #expect(!DroneTimerProbe.isPink(red: 120, green: 33, blue: 53), "a dark red under the floor")
        #expect(!DroneTimerProbe.isPink(red: 210, green: 40, blue: 50), "a red link")
        #expect(!DroneTimerProbe.isPink(red: 170, green: 165, blue: 180), "a grey road")

        let pink: (Int, Int) -> (red: UInt8, green: UInt8, blue: UInt8) = { _, _ in (218, 105, 132) }
        #expect(DroneTimerProbe.pinkCells(width: 16, height: 4, pixel: pink) == .max)
        #expect(DroneTimerProbe.pinkCells(width: 15, height: 4, pixel: pink) == 0, "too small for the grid")
        // One pink pixel in a 2 by 2 cell is more than an eighth of it.
        let corner = DroneTimerProbe.pinkCells(width: 32, height: 8) { x, y in
            x == 31 && y == 7 ? (218, 105, 132) : (20, 20, 26)
        }
        #expect(corner == 1 << 63)
    }

    @Test("The planes give the drawing's cells: BGRA exactly, both YCbCr formats within three cells, at odd and even sizes")
    func planesMatchDrawing() throws {
        for text in ["59:58", "0:00", ""] {
            let image = try CountdownDrawing.timer(text)
            let drawn = try Self.cells(image)
            for size in RegionRenderTests.sizes {
                // `buffers` lists BGRA first.
                var bgra: UInt64?
                for (format, name, attachments) in RegionRenderTests.buffers {
                    let pixels = try RegionRenderTests.pixelBuffer(image, width: size.width, height: size.height,
                                                                   format: format, attachments: attachments)
                    let context = "\(text.isEmpty ? "empty" : text) \(size.width)x\(size.height) \(name)"
                    let cells = try #require(try RegionGateTests.withPlanes(pixels) { DroneTimerPlanes.pinkCells($0) },
                                             "\(context)")
                    if format == kCVPixelFormatType_32BGRA {
                        bgra = cells
                        if size.width == image.width, size.height == image.height {
                            #expect(cells == drawn, "\(context)")
                        }
                    } else {
                        // 4:2:0 shares a chroma pair among two columns and two
                        // rows, so the lettering's soft edge gains or loses
                        // pink: a few edge cells, within the stability rule's
                        // five, so a still timer never reads as moving.
                        // `nv12Indexing` holds the planes' indexing exactly.
                        let reference = try #require(bgra, "\(context)")
                        #expect((cells ^ reference).nonzeroBitCount <= 3,
                                "\(context): \(cells.nonzeroBitCount) cells, BGRA \(reference.nonzeroBitCount)")
                    }
                    if text.isEmpty {
                        #expect(cells == 0, "\(context)")
                    } else {
                        #expect(cells.nonzeroBitCount >= 6, "\(context): \(cells.nonzeroBitCount) cells")
                    }
                }
            }
        }
    }

    @Test("NV12 planes give exactly the cells their luma lights, with the box starting on an odd column, in both ranges")
    func nv12Indexing() throws {
        // 1206 wide puts the box's left edge on column 801.
        let width = 1206, height = 2622
        let rect = DroneTimerProbe.textRect(width: width, height: height)
        let left = Int(rect.minX), top = Int(rect.minY), boxWidth = Int(rect.width), boxHeight = Int(rect.height)
        #expect(left % 2 == 1)
        let lit: UInt64 = 1 << 0 | 1 << 5 | 1 << 17 | 1 << 31 | 1 << 40 | 1 << 63
        // The recording's median pink in BT.709 full range: Y 131, Cb 128.5,
        // Cr 183.3. A dark pixel under that chroma is red 107, too dark.
        for videoRange in [false, true] {
            let luma8 = { (value: Double) in UInt8((videoRange ? 16 + value * 219 / 255 : value).rounded()) }
            let chroma8 = { (value: Double) in UInt8((videoRange ? 128 + (value - 128) * 224 / 255 : value).rounded()) }
            var luma = [UInt8](repeating: luma8(131), count: width * height)
            var chroma = [UInt8](repeating: 128, count: width * height / 2)
            for y in top..<(top + boxHeight) {
                for x in left..<(left + boxWidth) {
                    let cell = min(3, (y - top) * 4 / boxHeight) * 16 + min(15, (x - left) * 16 / boxWidth)
                    luma[y * width + x] = lit & (1 << UInt64(cell)) != 0 ? luma8(131) : luma8(20)
                    let pair = (y / 2) * width + (x / 2) * 2
                    chroma[pair] = chroma8(128.55)
                    chroma[pair + 1] = chroma8(183.26)
                }
            }
            let cells = try luma.withUnsafeBytes { lumaBytes in
                try chroma.withUnsafeBytes { chromaBytes in
                    DroneTimerPlanes.pinkCells(FramePlanes(
                        format: .nv12(videoRange: videoRange), width: width, height: height,
                        base: try #require(lumaBytes.baseAddress), bytesPerRow: width,
                        chroma: chromaBytes.baseAddress, chromaBytesPerRow: width))
                }
            }
            #expect(cells == lit, "video range \(videoRange): \(String(cells ?? 0, radix: 2))")
        }
    }

    @Test("Planes that cannot be read give no cells")
    func unreadable() throws {
        let width = 256, height = 256
        let bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeBytes { buffer in
            let base = try #require(buffer.baseAddress)
            let short = FramePlanes(format: .bgra, width: width, height: height, base: base, bytesPerRow: width)
            #expect(DroneTimerPlanes.pinkCells(short) == nil)
            let noChroma = FramePlanes(format: .nv12(videoRange: true), width: width, height: height, base: base,
                                       bytesPerRow: width, chroma: nil, chromaBytesPerRow: 0)
            #expect(DroneTimerPlanes.pinkCells(noChroma) == nil)
            let dark = FramePlanes(format: .bgra, width: width, height: height, base: base, bytesPerRow: width * 4)
            #expect(DroneTimerPlanes.pinkCells(dark) == 0)
        }
    }
}
