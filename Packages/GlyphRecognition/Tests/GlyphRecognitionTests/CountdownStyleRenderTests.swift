import CoreGraphics
import Foundation
import Testing
@testable import GlyphRecognitionImages
@testable import GlyphRecognition

/// The next hack countdown as each floating window style draws it, read back
/// from the pixels.
@Suite("Countdown styles in the floating window")
struct CountdownStyleRenderTests {
    /// Packed RGB, top row first, at `resolution` pixels per canvas unit.
    struct Picture: Equatable {
        let width: Int
        let height: Int
        let resolution: Int
        let pixels: [UInt8]

        /// The pixel under the canvas point (`x`, `y`).
        func colour(_ x: CGFloat, _ y: CGFloat) -> [Int] {
            let column = min(width - 1, max(0, Int(x * CGFloat(resolution))))
            let row = min(height - 1, max(0, Int(y * CGFloat(resolution))))
            let base = (row * width + column) * 3
            return [Int(pixels[base]), Int(pixels[base + 1]), Int(pixels[base + 2])]
        }

        /// Pixels that differ from `other`'s inside `rect`, in canvas units,
        /// among those whose centre `keeps`.
        func changed(from other: Picture, in rect: CGRect,
                     keeping keeps: (CGPoint) -> Bool = { _ in true }) -> Int {
            let scale = CGFloat(resolution)
            let xs = max(0, Int((rect.minX * scale).rounded(.down)))..<min(width, Int((rect.maxX * scale).rounded(.up)))
            let ys = max(0, Int((rect.minY * scale).rounded(.down)))..<min(height, Int((rect.maxY * scale).rounded(.up)))
            var count = 0
            for y in ys {
                for x in xs where keeps(CGPoint(x: (CGFloat(x) + 0.5) / scale, y: (CGFloat(y) + 0.5) / scale)) {
                    let base = (y * width + x) * 3
                    if pixels[base..<(base + 3)] != other.pixels[base..<(base + 3)] { count += 1 }
                }
            }
            return count
        }
    }

    static var palette: GlyphDisplayRenderer.Palette { GlyphDisplayRenderer.Palette() }

    /// The colour's channels as 0...255, as `render`'s bitmap stores them:
    /// the palette's colours are converted into its device RGB.
    static func bytes(_ colour: CGColor) -> [Int] {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            context.setFillColor(colour)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        // Little-endian BGRA in memory.
        return [Int(pixel[2]), Int(pixel[1]), Int(pixel[0])]
    }

    /// Whether `pixel` is `colour`, give or take antialiasing and rounding.
    static func near(_ pixel: [Int], _ colour: CGColor, tolerance: Int = 6) -> Bool {
        zip(pixel, bytes(colour)).allSatisfy { abs($0 - $1) <= tolerance }
    }

    static func render(_ snapshot: GlyphDisplaySnapshot, size: CGSize = CGSize(width: 640, height: 64),
                       resolution: Int = 2, windowCornerRadius: CGFloat = 0, countdown: WindowCountdown? = nil,
                       style: FloatingCountdownStyle? = nil,
                       symbols: [CountdownKind: CGImage] = [:], notice: String? = nil) throws -> Picture {
        let width = Int(size.width) * resolution, height = Int(size.height) * resolution
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else {
                throw CocoaError(.featureUnsupported)
            }
            context.scaleBy(x: CGFloat(resolution), y: CGFloat(resolution))
            let renderer = GlyphDisplayRenderer(table: nil, countdownSymbols: symbols)
            if let notice {
                renderer.draw(snapshot, in: context, size: size, atUptime: 10, windowCornerRadius: windowCornerRadius,
                              countdown: countdown, countdownStyle: style ?? .standard, notice: notice)
            } else if let style {
                renderer.draw(snapshot, in: context, size: size, atUptime: 10, windowCornerRadius: windowCornerRadius,
                              countdown: countdown, countdownStyle: style)
            } else if let countdown {
                renderer.draw(snapshot, in: context, size: size, atUptime: 10, windowCornerRadius: windowCornerRadius,
                              countdown: countdown)
            } else {
                // The call the window made before the countdown existed.
                renderer.draw(snapshot, in: context, size: size, atUptime: 10, windowCornerRadius: windowCornerRadius)
            }
        }
        // Little-endian BGRA in memory.
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for index in 0..<(width * height) {
            rgb[index * 3] = pixels[index * 4 + 2]
            rgb[index * 3 + 1] = pixels[index * 4 + 1]
            rgb[index * 3 + 2] = pixels[index * 4]
        }
        return Picture(width: width, height: height, resolution: resolution, pixels: rgb)
    }

    static func snapshot(slots: [SlotObservation] = [], expected: Int? = nil, state: TrackingState = .inactive,
                         currentSlotIndex: Int? = nil, inputSlotIndex: Int? = nil,
                         inputChecks: [InputCheckResult] = [], gear: GearDropDisplay? = nil,
                         hackOver: Bool? = nil) -> GlyphDisplaySnapshot {
        GlyphDisplaySnapshot(
            captureSessionID: CaptureSessionID(rawValue: 1), hackID: 1, revision: 1,
            liveness: .live, state: state, phaseSource: .headerText,
            acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 10,
            expectedSlotCount: expected, slots: slots, currentSlotIndex: currentSlotIndex,
            inputSlotIndex: inputSlotIndex,
            slotCountConflict: false, isFrozen: false, provisionalGlyph: nil,
            provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "11 rings",
            inputChecks: inputChecks, inputCheckRevision: inputChecks.count, gear: gear, hackOver: hackOver)
    }

    static func slots(_ count: Int) -> [SlotObservation] {
        let names = ["see", "truth", "future", "begin", "change"]
        return (0..<count).map { SlotObservation(index: $0, status: .confirmed, glyph: GlyphID(names[$0 % 5])) }
    }

    /// A check on every slot: the red outline and the mark are what a tile
    /// draws nearest its edges.
    static func checks(_ count: Int, _ verdict: InputCheckVerdict = .differs) -> [InputCheckResult] {
        (0..<count).map {
            InputCheckResult(sessionID: CaptureSessionID(rawValue: 1), hackID: 1, slotIndex: $0, attemptID: $0,
                             expectedGlyph: GlyphID("see"), verdict: verdict, reason: nil, sourceTime: 5,
                             startTime: 4, liftTime: 4.5, samples: [])
        }
    }

    /// Every state the window draws, from waiting through a hack to its end.
    static func everyState() -> [(String, GlyphDisplaySnapshot)] {
        [
            ("waiting", snapshot()),
            ("command", snapshot(state: .command)),
            ("presenting", snapshot(slots: slots(3), expected: 5, state: .presenting, currentSlotIndex: 2)),
            ("input", snapshot(slots: slots(5), expected: 5, state: .input, inputSlotIndex: 4,
                               inputChecks: checks(5))),
            ("input matched", snapshot(slots: slots(5), expected: 5, state: .input, inputSlotIndex: 2,
                                       inputChecks: checks(2, .matched))),
            ("interrupted", snapshot(slots: slots(4), expected: 5, state: .interrupted)),
            ("completed", snapshot(slots: slots(5), expected: 5, state: .completed)),
            ("gear", snapshot(state: .completed, gear: GearDropDisplay(state: .partial, hackID: 1, itemCount: 12)))
        ]
    }

    /// The hack's states, whose tiles must stay as they are.
    static func hackStates() -> [(String, GlyphDisplaySnapshot)] {
        everyState().filter { ["presenting", "input", "input matched", "interrupted", "completed"].contains($0.0) }
    }

    /// The canvases setup offers, the extremes Settings allows, and one
    /// between.
    static let canvases: [CGSize] = [
        CGSize(width: 640, height: 64), CGSize(width: 512, height: 64), CGSize(width: 640, height: 96),
        CGSize(width: 640, height: 128), CGSize(width: 256, height: 64), CGSize(width: 256, height: 192),
        CGSize(width: 640, height: 192), CGSize(width: 384, height: 96)
    ]

    /// No rounding, the window on the phone (380 points wide for a 10:1
    /// canvas) and a small window, as canvas units.
    static func cornerRadii(_ size: CGSize) -> [CGFloat] {
        [0, 9 * size.width / 380, 9 * size.width / 150]
    }

    static func portal(_ seconds: Int...) -> WindowCountdown? {
        WindowCountdown(portalSeconds: seconds, droneSeconds: nil)
    }

    static let drone = WindowCountdown(portalSeconds: [], droneSeconds: 3130)
    static let ready = WindowCountdown(portalSeconds: [], droneSeconds: nil, secondsReady: 0)

    // MARK: - Off

    @Test("With no countdown every style draws the window exactly as before the countdown existed",
          arguments: FloatingCountdownStyle.allCases)
    func nothingWithoutCountdown(style: FloatingCountdownStyle) throws {
        for size in Self.canvases {
            for radius in Self.cornerRadii(size) {
                for (name, model) in Self.everyState() {
                    let before = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius)
                    let off = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius,
                                              countdown: nil, style: style)
                    #expect(off == before, "\(style) \(name) \(size) radius \(radius)")
                    // A portal just ready is drawn by the colour style alone.
                    if style != .colour {
                        let ready = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius,
                                                    countdown: Self.ready, style: style)
                        #expect(ready == before, "\(style) \(name) \(size) radius \(radius), ready")
                    }
                }
            }
        }
    }

    @Test("A notice takes the waiting line's place once a hack is over, or gear-only capture's between drops, and never the command line, a hack's tiles or a drop being read")
    func noticeBetweenHacks() throws {
        let notice = "Reminder set for 14:32 · Alarm"
        let renderer = GlyphDisplayRenderer(table: nil)
        for size in Self.canvases {
            let waiting = Self.snapshot()
            let plain = try Self.render(waiting, size: size, resolution: 1)
            let noticed = try Self.render(waiting, size: size, resolution: 1, notice: notice)
            let row = renderer.contentRow(size)
            #expect(noticed.changed(from: plain, in: row) > 0, "\(size): the line changes")
            #expect(noticed.changed(from: plain, in: CGRect(origin: .zero, size: size)) == noticed.changed(from: plain, in: row),
                    "\(size): the edge stays as it was")
            let kept = Self.everyState().filter { !["waiting", "completed"].contains($0.0) }
            #expect(kept.map(\.0) == ["command", "presenting", "input", "input matched", "interrupted", "gear"])
            for (name, model) in kept {
                let before = try Self.render(model, size: size, resolution: 1)
                let after = try Self.render(model, size: size, resolution: 1, notice: notice)
                #expect(after == before, "\(name) \(size)")
            }
            // Gear-only capture between drops: the notice says its line there.
            let watching = Self.snapshot(gear: GearDropDisplay(state: .watching, hackID: 1, itemCount: 12))
            let watchingPlain = try Self.render(watching, size: size, resolution: 1)
            let watchingNoticed = try Self.render(watching, size: size, resolution: 1, notice: notice)
            #expect(watchingNoticed.changed(from: watchingPlain, in: row) > 0, "\(size): watching for gear")
        }
    }

    @Test("The border and the badge together are the style a player starts with")
    func standardStyle() throws {
        #expect(FloatingCountdownStyle.standard == .borderAndBadge)
        let model = Self.snapshot()
        let countdown = Self.portal(118, 185)
        #expect(try Self.render(model, countdown: countdown)
                == Self.render(model, countdown: countdown, style: .borderAndBadge))
    }

    // MARK: - The status edge gives way

    /// Every state whose edge is a status colour other than a warning, after
    /// the hack and with gear being read included.
    static func statusStates() -> [(String, GlyphDisplaySnapshot)] {
        everyState() + [
            ("hack over", snapshot(slots: slots(5), expected: 5, state: .interrupted, hackOver: true)),
            ("gear reading", snapshot(state: .interrupted, gear: GearDropDisplay(state: .reading, hackID: 1),
                                      hackOver: true)),
            ("gear read", snapshot(state: .interrupted, gear: GearDropDisplay(state: .read, hackID: 1, itemCount: 9),
                                   hackOver: true))
        ]
    }

    /// The edge's pixels away from the top edge's bar and the window's
    /// corners: both sides and the bottom, at several places along each.
    static func ringPoints(_ size: CGSize) -> [CGPoint] {
        let y = [size.height * 0.3, size.height * 0.5, size.height * 0.7]
        let x = [size.width * 0.1, size.width * 0.5, size.width * 0.9]
        return y.map { CGPoint(x: 1.5, y: $0) } + y.map { CGPoint(x: size.width - 1.5, y: $0) }
            + x.map { CGPoint(x: $0, y: size.height - 1.5) }
    }

    /// The top edge's middle row, every few units.
    static func topPoints(_ size: CGSize) -> [CGPoint] {
        stride(from: 3, to: size.width - 3, by: 6).map { CGPoint(x: $0, y: 2) }
    }

    @Test("While a countdown shows, the style takes the edge and no pixel of it is the status colour; with none, the status edge is drawn as before",
          arguments: FloatingCountdownStyle.allCases)
    func statusEdgeGivesWay(style: FloatingCountdownStyle) throws {
        let renderer = GlyphDisplayRenderer(table: nil)
        let size = CGSize(width: 640, height: 64)
        let countdowns = [Self.portal(118, 185, 260), Self.portal(300), Self.drone]
        var edges: [[[Int]]] = []
        for (name, model) in Self.statusStates() {
            let status = renderer.statusColour(model, atUptime: 10)
            let plain = try Self.render(model, countdown: nil, style: style)
            for point in Self.ringPoints(size) + Self.topPoints(size) {
                #expect(Self.near(plain.colour(point.x, point.y), status), "\(style) \(name) no countdown at \(point)")
            }
            for case let countdown? in countdowns {
                let label = "\(style) \(name) \(countdown.renderKey)"
                let shown = try Self.render(model, countdown: countdown, style: style)
                for point in Self.ringPoints(size) {
                    #expect(Self.near(shown.colour(point.x, point.y), Self.palette.countdownCalm), "\(label) at \(point)")
                }
                for point in Self.ringPoints(size) + Self.topPoints(size) {
                    #expect(!Self.near(shown.colour(point.x, point.y), status, tolerance: 12),
                            "\(label): the status colour at \(point)")
                }
                // Whatever the state, the same edge.
                edges.append((Self.ringPoints(size) + Self.topPoints(size)).map { shown.colour($0.x, $0.y) })
            }
        }
        let first = Array(edges.prefix(countdowns.count))
        for (index, edge) in edges.enumerated() {
            #expect(edge == first[index % countdowns.count], "\(style): the edge follows the state")
        }
    }

    @Test("A warning keeps its red edge while a countdown shows, and the style is still drawn",
          arguments: FloatingCountdownStyle.allCases)
    func warningKept(style: FloatingCountdownStyle) throws {
        let size = CGSize(width: 640, height: 64)
        let covered = GlyphDisplaySnapshot(
            captureSessionID: CaptureSessionID(rawValue: 1), hackID: 1, revision: 1, liveness: .live, state: .input,
            phaseSource: .headerText, acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 10,
            expectedSlotCount: 5, slots: Self.slots(5), currentSlotIndex: nil, inputSlotIndex: 2,
            indicatorsObstructed: true, slotCountConflict: false, isFrozen: true, provisionalGlyph: nil,
            provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "")
        #expect(covered.displayStatus(atUptime: 10).tone == .warning)
        let countdown = try #require(Self.portal(118, 185))
        let shown = try Self.render(covered, countdown: countdown, style: style)
        for point in Self.ringPoints(size) {
            #expect(Self.near(shown.colour(point.x, point.y), Self.palette.warning), "\(style) at \(point)")
        }
        if style != .colour {
            let red = try Self.render(covered, countdown: nil, style: style)
            #expect(shown.changed(from: red, in: CGRect(origin: .zero, size: size)) > 100, "\(style) not drawn")
        }
    }

    // MARK: - Border

    @Test("The border's bar is the window's top edge: lighter than the edge for the time left, darker for the rest, on the five minute scale")
    func borderScale() throws {
        let size = CGSize(width: 640, height: 64)
        let renderer = GlyphDisplayRenderer(table: nil)
        let bar = renderer.edgeBar(size, windowCornerRadius: 0)
        let ramp = renderer.edgeRamp(size)
        let frame = Self.palette.countdownCalm
        let lighter = renderer.lighter(frame), darker = renderer.darker(frame)
        let model = Self.snapshot()
        let y = bar.midY
        #expect(bar.minY == 0 && bar.height == renderer.ringWidth(size), "the bar is the top edge")
        for (seconds, fraction) in [(60, 0.2), (150, 0.5), (240, 0.8), (300, 1.0), (420, 1.0)] {
            let picture = try Self.render(model, countdown: Self.portal(seconds), style: .border)
            let end = bar.minX + CGFloat(fraction) * bar.width
            #expect(Self.near(picture.colour(bar.minX + ramp, y), lighter), "\(seconds) s at the start")
            #expect(Self.near(picture.colour(end - ramp, y), lighter), "\(seconds) s before its end")
            if fraction < 1 {
                #expect(Self.near(picture.colour(end + ramp, y), darker), "\(seconds) s after its end")
                #expect(Self.near(picture.colour(bar.maxX - ramp, y), darker), "\(seconds) s at the far end")
            }
            // The rest of the edge is the frame all round, and nothing is
            // drawn under the top edge.
            for point in Self.ringPoints(size) {
                #expect(Self.near(picture.colour(point.x, point.y), frame), "\(seconds) s edge at \(point)")
            }
            #expect(Self.near(picture.colour(320, bar.maxY + 2), Self.palette.background), "\(seconds) s under the bar")
        }
    }

    @Test("Other portals are the edge's own colour up to the furthest, notched where each between ends; the drone alone fills the bar over an hour")
    func borderOthersAndDrone() throws {
        let size = CGSize(width: 640, height: 64)
        let renderer = GlyphDisplayRenderer(table: nil)
        let bar = renderer.edgeBar(size, windowCornerRadius: 0)
        let model = Self.snapshot()
        let frame = Self.palette.countdownCalm
        let lighter = renderer.lighter(frame), darker = renderer.darker(frame)
        func x(_ seconds: Double) -> CGFloat { bar.minX + CGFloat(seconds / 300) * bar.width }
        let several = try Self.render(model, countdown: Self.portal(60, 150, 240), style: .border)
        #expect(Self.near(several.colour(x(30), bar.midY), lighter))
        #expect(Self.near(several.colour(x(100), bar.midY), frame))
        #expect(Self.near(several.colour(x(150), bar.midY), darker), "notch at 150 s")
        #expect(Self.near(several.colour(x(200), bar.midY), frame))
        #expect(Self.near(several.colour(x(270), bar.midY), darker))

        // 3130 of 3600 s: lighter to 0.87 of the bar.
        let picture = try Self.render(model, countdown: Self.drone, style: .border)
        for fraction in [0.1, 0.4, 0.8] {
            #expect(Self.near(picture.colour(bar.minX + CGFloat(fraction) * bar.width, bar.midY), lighter),
                    "drone at \(fraction)")
        }
        #expect(Self.near(picture.colour(bar.minX + 0.95 * bar.width, bar.midY), darker))
    }

    @Test("The top edge changes tone no faster than the window finder follows, even in a small window")
    func edgeStepsStaySmooth() throws {
        let renderer = GlyphDisplayRenderer(table: nil)
        for size in Self.canvases {
            // A canvas unit at its narrowest on screen: a window 0.45 capture
            // pixels to a 640-unit canvas's unit, as wide for any other.
            let unitsPerPixel = 1 / (0.45 * 640 / size.width)
            for style in [FloatingCountdownStyle.border, .blocks] {
                for case let countdown? in [Self.portal(150), Self.portal(60, 150, 240), Self.drone, Self.portal(8)] {
                    let picture = try Self.render(Self.snapshot(), size: size, resolution: 4, countdown: countdown,
                                                  style: style)
                    let y = renderer.ringWidth(size) / 2
                    var previous = picture.colour(0, y)
                    var largest = 0
                    for x in stride(from: unitsPerPixel, to: size.width, by: unitsPerPixel) {
                        let pixel = picture.colour(x, y)
                        largest = max(largest, zip(pixel, previous).map { abs($0 - $1) }.max() ?? 0)
                        previous = pixel
                    }
                    // The orange time left of the last ten seconds is a
                    // short stretch the finder may leave out.
                    if !countdown.isAlert {
                        #expect(largest <= 20, "\(style) \(size) \(countdown.renderKey): step \(largest)")
                    }
                }
            }
        }
    }

    // MARK: - Blocks

    @Test("Blocks along the top edge: one a minute, lighter for each whole minute left, the last draining, the gaps the edge's colour")
    func blocksScale() throws {
        let size = CGSize(width: 640, height: 64)
        let renderer = GlyphDisplayRenderer(table: nil)
        let model = Self.snapshot()
        let ramp = renderer.edgeRamp(size)
        let frame = Self.palette.countdownCalm
        let lighter = renderer.lighter(frame), darker = renderer.darker(frame)
        for (seconds, full) in [(150, 2.5), (300, 5.0), (420, 5.0), (90, 1.5)] {
            let countdown = try #require(Self.portal(seconds))
            let blocks = renderer.edgeBlocks(countdown, size: size, windowCornerRadius: 0)
            #expect(blocks.count == 5)
            let picture = try Self.render(model, countdown: countdown, style: .blocks)
            for (index, block) in blocks.enumerated() {
                #expect(block.minY == 0 && block.height == renderer.ringWidth(size), "in the top edge")
                let left = picture.colour(block.minX + ramp, block.midY)
                let right = picture.colour(block.maxX - ramp, block.midY)
                let expectLeft = Double(index) < full ? lighter : darker
                let expectRight = Double(index + 1) <= full ? lighter : darker
                #expect(Self.near(left, expectLeft), "\(seconds) s block \(index) left")
                #expect(Self.near(right, expectRight), "\(seconds) s block \(index) right")
                if index > 0 {
                    #expect(Self.near(picture.colour(block.minX - ramp / 2, block.midY), frame),
                            "\(seconds) s gap before block \(index)")
                }
            }
        }
        let droneBlocks = renderer.edgeBlocks(try #require(Self.drone), size: size, windowCornerRadius: 0)
        #expect(droneBlocks.count == 12, "the drone's hour in five-minute blocks")
        let shortDrone = try #require(WindowCountdown(portalSeconds: [], droneSeconds: 200, droneOnHourScale: false))
        let shortBlocks = renderer.edgeBlocks(shortDrone, size: size, windowCornerRadius: 0)
        #expect(shortBlocks.count == 5, "a drone shown only under five minutes, on the portals' minutes")
        // 200 s on five minutes: three full blocks, the fourth a third full, the fifth empty.
        let drone = try Self.render(model, countdown: shortDrone, style: .blocks)
        func left(_ index: Int) -> [Int] { drone.colour(shortBlocks[index].minX + ramp, shortBlocks[index].midY) }
        func right(_ index: Int) -> [Int] { drone.colour(shortBlocks[index].maxX - ramp, shortBlocks[index].midY) }
        func same(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 6 } }
        let full = left(0)
        for index in 0..<3 {
            #expect(same(left(index), full) && same(right(index), full), "block \(index) full")
        }
        #expect(same(left(3), full), "the fourth block starts full")
        #expect(!same(right(3), full), "and drains before its end")
        #expect(same(left(4), right(3)) && same(right(4), right(3)), "the fifth is empty")
    }

    // MARK: - Badge

    @Test("The badge's clock reads the nearest portal and +N the others; the drone alone shows its symbol")
    func badgeClock() throws {
        let size = CGSize(width: 640, height: 64)
        let renderer = GlyphDisplayRenderer(table: nil, countdownSymbols: [.drone: try Self.symbol()])
        for (seconds, text) in [(0, "0:00"), (150, "2:30"), (300, "5:00"), (420, "7:00")] {
            let badge = renderer.badgeLayout(try #require(Self.portal(seconds)), size: size, windowCornerRadius: 0)
            #expect(badge.clock == text)
            #expect(badge.plus == nil)
            #expect(badge.symbol == nil)
        }
        let several = renderer.badgeLayout(try #require(Self.portal(40, 150, 420)), size: size, windowCornerRadius: 0)
        #expect(several.clock == "0:40" && several.plus == "+2")
        let drone = renderer.badgeLayout(try #require(Self.drone), size: size, windowCornerRadius: 0)
        #expect(drone.clock == "52:10" && drone.plus == nil)
        let symbol = try #require(drone.symbol)
        #expect(symbol.maxX <= drone.clockX, "the symbol comes first")
        // The pill is drawn where its layout says, in white.
        let picture = try Self.render(Self.snapshot(), countdown: Self.portal(150), style: .badge)
        let badge = renderer.badgeLayout(try #require(Self.portal(150)), size: size, windowCornerRadius: 0)
        #expect(Self.near(picture.colour(badge.pill.minX + badge.pill.height / 2, badge.pill.minY + 1.5),
                          Self.palette.primaryText))
    }

    /// A symbol whose top half is black, as the app draws the symbols in
    /// the background colour, and bottom half empty.
    static func symbol() throws -> CGImage {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<(side / 2) {
            for x in 0..<side { pixels[(y * side + x) * 4 + 3] = 255 }
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        return try #require(CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    @Test("The drone's symbol on the badge is drawn the right way up")
    func droneSymbolOrientation() throws {
        let symbol = try Self.symbol()
        let size = CGSize(width: 640, height: 64)
        let picture = try Self.render(Self.snapshot(), resolution: 4, countdown: Self.drone, style: .badge,
                                      symbols: [.drone: symbol])
        let drone = try #require(Self.drone)
        let box = try #require(GlyphDisplayRenderer(table: nil, countdownSymbols: [.drone: symbol])
            .badgeLayout(drone, size: size, windowCornerRadius: 0).symbol)
        // Its dark half on the white pill.
        var top = 0, bottom = 0
        for y in stride(from: box.minY, to: box.maxY, by: 0.25) {
            for x in stride(from: box.minX, to: box.maxX, by: 0.25) {
                let dark = picture.colour(x, y).allSatisfy { $0 < 80 }
                if dark { if y < box.midY { top += 1 } else { bottom += 1 } }
            }
        }
        #expect(top > 100 && bottom == 0, "top \(top), bottom \(bottom)")
    }

    // MARK: - Colour

    @Test("Colour: calm between hacks and during one, the alert in the last ten seconds, a flash when ready")
    func colourStyle() throws {
        let renderer = GlyphDisplayRenderer(table: nil)
        let point = CGPoint(x: 320, y: 2)
        let waiting = Self.snapshot()
        let input = Self.snapshot(slots: Self.slots(5), expected: 5, state: .input, inputSlotIndex: 2)
        func edge(_ model: GlyphDisplaySnapshot, _ countdown: WindowCountdown?) throws -> [Int] {
            try Self.render(model, countdown: countdown, style: .colour).colour(point.x, point.y)
        }
        for seconds in [150, 300, 420, 11] {
            #expect(Self.near(try edge(waiting, Self.portal(seconds)), Self.palette.countdownCalm), "\(seconds) s")
            #expect(Self.near(try edge(input, Self.portal(seconds)), Self.palette.countdownCalm),
                    "\(seconds) s during a hack")
        }
        for seconds in [10, 8, 1] {
            #expect(Self.near(try edge(waiting, Self.portal(seconds)), Self.palette.countdownAlert), "\(seconds) s")
            #expect(Self.near(try edge(input, Self.portal(seconds)), Self.palette.countdownAlert),
                    "\(seconds) s during a hack")
        }
        // The drone alone is calm, and never alerts.
        #expect(Self.near(try edge(waiting, Self.drone), Self.palette.countdownCalm))
        #expect(Self.near(try edge(waiting, WindowCountdown(portalSeconds: [], droneSeconds: 5)),
                          Self.palette.countdownCalm))
        // Ready: on, off, on, then the window as before.
        let flashes = try (0..<3).map {
            try edge(waiting, WindowCountdown(portalSeconds: [], droneSeconds: nil, secondsReady: $0))
        }
        #expect(Self.near(flashes[0], Self.palette.primaryText))
        #expect(Self.near(flashes[1], Self.palette.countdownCalm))
        #expect(Self.near(flashes[2], Self.palette.primaryText))
        #expect(Self.near(try edge(waiting, nil), renderer.statusColour(waiting, atUptime: 10)))
    }

    // MARK: - Every style

    @Test("In its last ten seconds a portal countdown takes the alert colour in every style")
    func alertColour() throws {
        let size = CGSize(width: 640, height: 64)
        let renderer = GlyphDisplayRenderer(table: nil)
        let model = Self.snapshot()
        let alert = Self.palette.countdownAlert
        let countdown = try #require(Self.portal(8, 200))
        let calm = try #require(Self.portal(11, 200))
        // Border and blocks: the whole edge, the bar's other portal in the
        // edge's own colour.
        let bar = renderer.edgeBar(size, windowCornerRadius: 0)
        let border = try Self.render(model, countdown: countdown, style: .border)
        #expect(Self.near(border.colour(2, 32), alert))
        #expect(Self.near(border.colour(bar.minX + bar.width * 0.4, bar.midY), alert))
        #expect(!Self.near(try Self.render(model, countdown: calm, style: .border).colour(2, 32), alert))
        let blocks = try Self.render(model, countdown: countdown, style: .blocks)
        #expect(Self.near(blocks.colour(2, 32), alert))
        // Badge: the pill; its edge stays calm.
        let pill = renderer.badgeLayout(countdown, size: size, windowCornerRadius: 0).pill
        let badge = try Self.render(model, countdown: countdown, style: .badge)
        #expect(Self.near(badge.colour(pill.minX + pill.height / 2, pill.minY + 1.5), alert))
        #expect(Self.near(badge.colour(2, 32), Self.palette.countdownCalm))
        // Colour: the edge.
        #expect(Self.near(try Self.render(model, countdown: countdown, style: .colour).colour(320, 2), alert))
    }

    @Test("During a hack the tiles, check marks and red outlines are drawn exactly as without a countdown",
          arguments: [FloatingCountdownStyle.border, .blocks, .colour])
    func hackUnchanged(style: FloatingCountdownStyle) throws {
        let renderer = GlyphDisplayRenderer(table: nil)
        let countdowns = [Self.portal(118, 185, 260), Self.portal(8), Self.drone]
        for size in Self.canvases {
            for radius in Self.cornerRadii(size) {
                let tiles = Self.tileArea(renderer, size: size, windowCornerRadius: radius)
                for (name, model) in Self.hackStates() {
                    let plain = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius)
                    for case let countdown? in countdowns {
                        let shown = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius,
                                                    countdown: countdown, style: style)
                        let label = "\(style) \(name) \(size) radius \(radius) \(countdown.renderKey)"
                        #expect(shown.changed(from: plain, in: tiles.rect, keeping: tiles.keeps) == 0,
                                "\(label): the tiles changed")
                        #expect(shown.changed(from: plain, in: CGRect(origin: .zero, size: size)) > 20,
                                "\(label): nothing drawn")
                    }
                }
            }
        }
        // And at the phone's density.
        let model = Self.everyState()[3].1, size = Self.canvases[0]
        let tiles = Self.tileArea(renderer, size: size, windowCornerRadius: 15)
        let plain = try Self.render(model, size: size, resolution: 2, windowCornerRadius: 15)
        let shown = try Self.render(model, size: size, resolution: 2, windowCornerRadius: 15,
                                    countdown: Self.portal(118, 185), style: style)
        #expect(shown.changed(from: plain, in: tiles.rect, keeping: tiles.keeps) == 0)
    }

    /// Where the tiles draw: the row, with what a red outline draws past
    /// it, inside the status edge. With a large corner radius the edge's
    /// inner corner reaches into the row's corners, and a countdown
    /// recolours that.
    static func tileArea(_ renderer: GlyphDisplayRenderer, size: CGSize,
                         windowCornerRadius: CGFloat) -> (rect: CGRect, keeps: (CGPoint) -> Bool) {
        let row = renderer.contentRow(size)
        let overhang = max(0, renderer.differsStrokeWidth(row) / 2 - GlyphDisplayRenderer.differsInset)
        let edge = renderer.ringWidth(size)
        let inner = renderer.innerCornerRadius(size, windowCornerRadius: windowCornerRadius)
        let content = CGRect(origin: .zero, size: size).insetBy(dx: edge, dy: edge)
        // A pixel the edge's antialiased inner corner can reach is left out.
        let keeps = { (point: CGPoint) -> Bool in
            let cx = min(max(point.x, content.minX + inner), content.maxX - inner)
            let cy = min(max(point.y, content.minY + inner), content.maxY - inner)
            return hypot(point.x - cx, point.y - cy) <= inner - 1.5
        }
        return (row.insetBy(dx: -overhang, dy: -overhang), keeps)
    }

    @Test("Beside the badge the row narrows, and every tile, check mark and outline stays whole, at every Settings size",
          arguments: [FloatingCountdownStyle.badge, .borderAndBadge])
    func badgeKeepsTilesWhole(style: FloatingCountdownStyle) throws {
        let symbols = [CountdownKind.drone: try Self.symbol()]
        let renderer = GlyphDisplayRenderer(table: nil, countdownSymbols: symbols)
        let countdowns = [Self.portal(118, 185, 260), Self.portal(8), Self.drone,
                          WindowCountdown(portalSeconds: [], droneSeconds: 3600)]
        // Every size Settings allows, geometry only: the row, which the
        // tiles keep inside, ends before the pill.
        for width in stride(from: 256, through: 640, by: 16) {
            for height in stride(from: 64, through: 192, by: 8) {
                let size = CGSize(width: width, height: height)
                let full = renderer.contentRow(size)
                for radius in [0, 9 * CGFloat(width) / 380, 9 * CGFloat(width) / 150] {
                    for case let countdown? in countdowns {
                        let badge = renderer.badgeLayout(countdown, size: size, windowCornerRadius: radius)
                        let row = renderer.contentRow(size, besides: badge)
                        let label = "\(width)x\(height) radius \(radius) \(countdown.renderKey)"
                        #expect(row.maxX + GlyphDisplayRenderer.CountdownBadge.rowGap <= badge.pill.minX + 0.001,
                                "\(label)")
                        #expect(row.minX == full.minX && row.minY == full.minY && row.height == full.height,
                                "\(label): only the row's right end moves")
                        // The pill is held to a share of the row, so the
                        // tiles keep most of it.
                        #expect(row.width >= full.width * 0.55, "\(label): row \(row.width) of \(full.width)")
                    }
                }
            }
        }
        // The pixels at the sizes setup offers: around the pill they are
        // those of the window with no tiles at all.
        for size in Self.canvases {
            for radius in Self.cornerRadii(size) {
                for (name, model) in Self.hackStates() {
                    for case let countdown? in countdowns {
                        let label = "\(style) \(name) \(size) radius \(radius) \(countdown.renderKey)"
                        let shown = try Self.render(model, size: size, resolution: 1, windowCornerRadius: radius,
                                                    countdown: countdown, style: style, symbols: symbols)
                        let empty = try Self.render(Self.snapshot(state: model.state), size: size, resolution: 1,
                                                    windowCornerRadius: radius, countdown: countdown, style: style,
                                                    symbols: symbols)
                        let pill = renderer.badgeLayout(countdown, size: size, windowCornerRadius: radius).pill
                        #expect(shown.changed(from: empty, in: pill.insetBy(dx: -1, dy: -1)) == 0,
                                "\(label): a tile reached the pill")
                    }
                }
            }
        }
    }

    @Test("Every style's parts fit every canvas size Settings offers and every window size iOS gives")
    func fitsEverySize() throws {
        let renderer = GlyphDisplayRenderer(table: nil, countdownSymbols: [.drone: try Self.symbol()])
        let countdowns = [Self.portal(118, 185, 260), Self.portal(300), Self.drone,
                          WindowCountdown(portalSeconds: [], droneSeconds: 3600)]
        let slack: CGFloat = 0.001
        for width in stride(from: 256, through: 640, by: 16) {
            for height in stride(from: 64, through: 192, by: 8) {
                let canvas = PiPCanvasConfiguration(width: width, height: height)
                let size = CGSize(width: width, height: height)
                let row = renderer.contentRow(size)
                let edge = renderer.ringWidth(size)
                // A tall canvas's red outline reaches past the row's top.
                let overhang = max(0, renderer.differsStrokeWidth(row) / 2 - GlyphDisplayRenderer.differsInset)
                for windowWidth in [nil, 150.0, 250, 380, 600] {
                    let radius = CGFloat(canvas.cornerRadius(windowWidth: windowWidth))
                    let corner = max(radius, edge)
                    let label = "\(width)x\(height) window \(windowWidth ?? 0)"
                    // Border and blocks are the top edge, above anything a
                    // tile draws, where the edge is straight.
                    let bar = renderer.edgeBar(size, windowCornerRadius: radius)
                    #expect(bar.minY == 0 && abs(bar.maxY - edge) < slack, "\(label): bar \(bar)")
                    #expect(bar.maxY <= row.minY - overhang - 1 + slack, "\(label): bar \(bar)")
                    #expect(bar.minX >= corner - slack && bar.maxX <= size.width - corner + slack, "\(label): bar \(bar)")
                    for case let countdown? in countdowns {
                        let blocks = renderer.edgeBlocks(countdown, size: size, windowCornerRadius: radius)
                        #expect(blocks.count == (countdown.portalSeconds.isEmpty ? 12 : 5), "\(label)")
                        for block in blocks {
                            // Wider than a change of tone takes on each side.
                            #expect(block.width >= 2 * renderer.edgeRamp(size), "\(label): block \(block)")
                            #expect(block.minY == 0 && abs(block.maxY - edge) < slack, "\(label): block \(block)")
                            #expect(block.minX >= corner - slack && block.maxX <= size.width - corner + slack,
                                    "\(label): block \(block)")
                        }
                        // The badge inside the edge, clear of the window's
                        // rounded corner and of the border's bar.
                        let badge = renderer.badgeLayout(countdown, size: size, windowCornerRadius: radius)
                        let pill = badge.pill
                        let inner = renderer.innerCornerRadius(size, windowCornerRadius: radius)
                        #expect(pill.maxY <= size.height - edge - 3 + slack, "\(label): pill \(pill)")
                        #expect(pill.minY >= bar.maxY + 1 - slack, "\(label): pill \(pill) under the bar \(bar)")
                        #expect(pill.maxX <= size.width - edge - 3 + slack, "\(label): pill \(pill)")
                        // Where the inner corner rounds, the pill's own round
                        // end keeps inside it.
                        let cornerCentre = CGPoint(x: size.width - edge - inner, y: size.height - edge - inner)
                        let endCentre = CGPoint(x: pill.maxX - pill.height / 2, y: pill.midY)
                        if endCentre.x > cornerCentre.x, endCentre.y > cornerCentre.y {
                            let distance = hypot(endCentre.x - cornerCentre.x, endCentre.y - cornerCentre.y)
                            #expect(distance + pill.height / 2 <= inner + slack, "\(label): pill in the corner")
                        }
                        #expect(badge.fontSize >= 8, "\(label): font \(badge.fontSize)")
                    }
                }
            }
        }
    }
}
