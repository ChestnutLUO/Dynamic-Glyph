import CoreGraphics
import Foundation
import Testing
import GlyphCoreCxx
import GlyphRecognitionImages
@testable import GlyphRecognition

/// Every countdown style against the readers that find the app's own window
/// in the game's picture: the slot strip's reading beside the window's side
/// and below its lower edge, on both engines. The header's window finder is
/// tried in `FloatingWindowFinderTests`.
///
/// The recorded windows of `Fixtures/WindowCover` and
/// `Fixtures/WindowLowerEdge` are replaced, on the same pixels, by the window
/// the app's renderer draws today in each style, so the game around them is
/// the recording's own.
@Suite("Countdown styles beside the slot strip")
struct CountdownStyleWindowTests {
    /// What each style is drawn with: a portal countdown across the five
    /// minute scale, its last ten seconds, several portals, the drone alone
    /// and with a portal, and a portal just ready.
    static let sweep: [(name: String, countdown: WindowCountdown?)] = [
        ("300 s", WindowCountdown(portalSeconds: [300], droneSeconds: nil)),
        ("250 s", WindowCountdown(portalSeconds: [250], droneSeconds: nil)),
        ("210 s", WindowCountdown(portalSeconds: [210], droneSeconds: nil)),
        ("150 s", WindowCountdown(portalSeconds: [150], droneSeconds: nil)),
        ("100 s", WindowCountdown(portalSeconds: [100], droneSeconds: nil)),
        ("60 s", WindowCountdown(portalSeconds: [60], droneSeconds: nil)),
        ("20 s", WindowCountdown(portalSeconds: [20], droneSeconds: nil)),
        ("8 s", WindowCountdown(portalSeconds: [8], droneSeconds: nil)),
        ("1 s", WindowCountdown(portalSeconds: [1], droneSeconds: nil)),
        ("40, 150 and 420 s", WindowCountdown(portalSeconds: [40, 150, 420], droneSeconds: nil)),
        ("118, 185 and 260 s", WindowCountdown(portalSeconds: [118, 185, 260], droneSeconds: nil)),
        ("drone 3130 s", WindowCountdown(portalSeconds: [], droneSeconds: 3130)),
        ("drone 600 s", WindowCountdown(portalSeconds: [], droneSeconds: 600)),
        ("118 s and the drone", WindowCountdown(portalSeconds: [118], droneSeconds: 3000)),
        ("ready", WindowCountdown(portalSeconds: [], droneSeconds: nil, secondsReady: 0)),
    ]

    /// The screen is 393 points wide in the 603 px captures.
    static let pixelsPerPoint = 603.0 / 393.0

    /// Our window as the game's picture shows it: the setup demo `elapsed`
    /// seconds in, drawn by the app's renderer for `canvas` and scaled to
    /// `width` x `height` pixels with smoothing, as packed RGB rows.
    static func window(_ style: FloatingCountdownStyle, _ countdown: WindowCountdown?,
                       canvas: PiPCanvasConfiguration, width: Int, height: Int,
                       elapsed: Double = 7.5) throws -> [UInt8] {
        let demo = SetupDemo(table: nil)
        let picture = try #require(GlyphDisplayRenderer(table: demo.table).image(
            demo.snapshot(at: elapsed, uptime: 100), canvas: canvas, atUptime: 100,
            windowWidth: Double(width) / Self.pixelsPerPoint, countdown: countdown, countdownStyle: style))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: width, height: height,
                                                 bitsPerComponent: 8, bytesPerRow: width * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for index in 0..<(width * height) {
            rgb[index * 3] = rgba[index * 4]; rgb[index * 3 + 1] = rgba[index * 4 + 1]
            rgb[index * 3 + 2] = rgba[index * 4 + 2]
        }
        return rgb
    }

    /// `band` with `window` pasted at `origin`, where `inside` says so.
    static func paste(_ window: [UInt8], width: Int, height: Int, into band: FrameTopBand, at origin: (x: Int, y: Int),
                      inside: (Int, Int) -> Bool = { _, _ in true }) throws -> FrameTopBand {
        var canvas = WindowLowerEdgeTests.Canvas(band)
        for y in 0..<height {
            for x in 0..<width where inside(origin.x + x, origin.y + y) {
                let target = (x: origin.x + x, y: origin.y + y)
                guard target.x >= 0, target.x < canvas.width, target.y >= 0, target.y < canvas.height else { continue }
                let source = (y * width + x) * 3
                canvas[target.x, target.y] = Array(window[source..<(source + 3)])
            }
        }
        return try canvas.band()
    }

    // MARK: Beside the window's side

    /// The recorded window of the `WindowCover` frames: a 4:3 canvas, 284 x
    /// 213 px, its inner side on column 304.
    static let coverWindow = (x: 304, y: 106, width: 284, height: 213)
    static let coverCanvas = PiPCanvasConfiguration(width: 256, height: 192)

    /// The frame with the recorded window blacked out and ours drawn at row
    /// `top`, over the same columns, or over the mirrored columns of the
    /// mirrored frame. Black is the game's own colour around the slot row.
    static func coverFrame(_ file: String, style: FloatingCountdownStyle, countdown: WindowCountdown?, top: Int,
                           mirrored: Bool) throws -> FrameTopBand {
        let source = try WindowCoverTests.band(file)
        var canvas = WindowLowerEdgeTests.Canvas(mirrored ? try WindowCoverTests.mirrored(source) : source)
        let window = coverWindow
        let left = mirrored ? canvas.width - window.x - window.width : window.x
        canvas.fill(rows: window.y..<(window.y + window.height), columns: left..<(left + window.width)) { _, _ in
            [0, 0, 0]
        }
        let pixels = try Self.window(style, countdown, canvas: coverCanvas, width: window.width, height: window.height)
        return try paste(pixels, width: window.width, height: window.height, into: try canvas.band(),
                         at: (left, top))
    }

    /// At the recorded window's place, and raised so that the bottom of its
    /// interior, where the badge is, crosses the slot strip's rows.
    static let coverTops = [coverWindow.y, 40]

    @Test("Beside our window's side the visible indicators read the same in every style, either side, on both engines",
          arguments: FloatingCountdownStyle.allCases)
    func besideTheSide(style: FloatingCountdownStyle) throws {
        let reader = SlotStripReader()
        for (file, slots, highlight) in WindowCoverTests.inputFrames {
            for (name, countdown) in Self.sweep {
                for top in Self.coverTops {
                    for mirrored in [false, true] {
                        let label = "\(style) \(name) \(file) top \(top)\(mirrored ? " mirrored" : "")"
                        let band = try Self.coverFrame(file, style: style, countdown: countdown, top: top,
                                                       mirrored: mirrored)
                        let observation = reader.observe(band)
                        try WindowCoverTests.expectInput(observation, width: band.image.width, slots: slots,
                                                         highlight: highlight, mirrored: mirrored, label)
                        CxxSlotStripTests.expectEqual(CxxSlotStripTests.readCxx(band).reading, observation.cover,
                                                      label)
                    }
                }
            }
        }
    }

    // MARK: Below the window's lower edge

    /// The recorded window of the `WindowLowerEdge` cut frames: a 10:1
    /// canvas, 565 x 57 px from row 108, its ring ending on row 164.
    static let edgeWindow = (x: 19, y: 108, width: 565, height: 57)

    /// The recorded window's outline, row by row: from the first to the last
    /// column lit beyond the black around it, within its pointed ends. The
    /// first indicator's glow starts at column 62, so the ends are looked for
    /// outside the columns the row can reach.
    static func lens(_ band: FrameTopBand) -> [Int: ClosedRange<Int>] {
        var spans: [Int: ClosedRange<Int>] = [:]
        let image = band.image
        func lit(_ x: Int, _ y: Int) -> Bool {
            let (r, g, b) = image[x, y]
            return max(r, max(g, b)) >= 30
        }
        for y in edgeWindow.y..<(edgeWindow.y + edgeWindow.height) {
            guard let first = (0..<62).first(where: { lit($0, y) }),
                  let last = (541..<image.width).last(where: { lit($0, y) }) else { continue }
            spans[y] = first...last
        }
        return spans
    }

    /// The cut frame with ours in place of the recorded window: clipped to
    /// the recorded outline, as the system clips the thin window, or as a
    /// plain rectangle over the same rows and columns.
    static func edgeFrame(_ file: String, style: FloatingCountdownStyle, countdown: WindowCountdown?,
                          clipped: Bool) throws -> FrameTopBand {
        let band = try WindowLowerEdgeTests.band(file)
        let window = edgeWindow
        let pixels = try Self.window(style, countdown, canvas: .standard, width: window.width, height: window.height)
        guard clipped else {
            return try paste(pixels, width: window.width, height: window.height, into: band, at: (window.x, window.y))
        }
        let spans = lens(band)
        return try paste(pixels, width: window.width, height: window.height, into: band,
                         at: (window.x, window.y)) { x, y in spans[y]?.contains(x) ?? false }
    }

    @Test("Below our window's lower edge the five slots read the same in every style, on both engines",
          arguments: FloatingCountdownStyle.allCases)
    func belowTheLowerEdge(style: FloatingCountdownStyle) throws {
        for (file, highlight, timer) in WindowLowerEdgeTests.cutFrames {
            for (name, countdown) in Self.sweep {
                for clipped in [true, false] {
                    let label = "\(style) \(name) \(file)\(clipped ? " clipped" : "")"
                    let band = try Self.edgeFrame(file, style: style, countdown: countdown, clipped: clipped)
                    WindowLowerEdgeTests.expectFiveSlots(WindowLowerEdgeTests.bothArms(band, label),
                                                         highlight: highlight, timer: timer, label)
                    for dy in [-2, 2] {
                        let moved = "\(label) moved \(dy)"
                        WindowLowerEdgeTests.expectFiveSlots(
                            WindowLowerEdgeTests.bothArms(try WindowLowerEdgeTests.shifted(band, dx: 0, dy: dy), moved),
                            highlight: highlight, timer: timer, moved)
                    }
                }
            }
        }
    }

    @Test("Our window drawn without a countdown reads as the recorded window does")
    func withoutCountdown() throws {
        for (file, highlight, timer) in WindowLowerEdgeTests.cutFrames {
            for clipped in [true, false] {
                let label = "\(file)\(clipped ? " clipped" : "")"
                let band = try Self.edgeFrame(file, style: .standard, countdown: nil, clipped: clipped)
                WindowLowerEdgeTests.expectFiveSlots(WindowLowerEdgeTests.bothArms(band, label),
                                                     highlight: highlight, timer: timer, label)
            }
        }
        let reader = SlotStripReader()
        for (file, slots, highlight) in WindowCoverTests.inputFrames {
            for top in Self.coverTops {
                for mirrored in [false, true] {
                    let band = try Self.coverFrame(file, style: .standard, countdown: nil, top: top, mirrored: mirrored)
                    try WindowCoverTests.expectInput(reader.observe(band), width: band.image.width, slots: slots,
                                                     highlight: highlight, mirrored: mirrored,
                                                     "\(file) top \(top)\(mirrored ? " mirrored" : "")")
                }
            }
        }
    }
}
