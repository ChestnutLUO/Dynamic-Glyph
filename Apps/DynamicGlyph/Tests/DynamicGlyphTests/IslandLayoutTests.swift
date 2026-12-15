import Foundation
import SwiftUI
import Testing
import GlyphRecognition

/// The expanded Dynamic Island's regions, measured from the widget's own
/// views and stacked as the iOS 27 simulator stacked them on a 402-point
/// wide phone: the Island 374 points wide, its
/// first row of content 19 points below its top edge and its last 19 to 21
/// above its bottom edge, the centre region starting 36 points down, below
/// the camera, and the bottom region below whichever of the side and centre
/// regions ends lower. The system never draws the Island taller than 160
/// points; what does not fit is cut. With this stacking the hack's tiles
/// measured 152 points in the simulator and the countdown's clock over its
/// bar 153.
@MainActor
@Suite("Expanded Dynamic Island height")
struct IslandLayoutTests {
    static let maximumHeight: CGFloat = 160
    static let topInset: CGFloat = 19
    static let bottomInset: CGFloat = 21
    static let centreTop: CGFloat = 36
    /// Region widths as the simulator drew their content: the bottom inset
    /// 18 points from each side, the centre between the camera's sides.
    static let sideWidth: CGFloat = 120
    static let centreWidth: CGFloat = 180
    static let bottomWidth: CGFloat = 338

    /// The view's height when offered `width`, at the screen's scale of 1.
    func height(_ view: some View, width: CGFloat) -> CGFloat {
        let renderer = ImageRenderer(content: view.frame(width: width))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = 1
        return renderer.cgImage.map { CGFloat($0.height) } ?? 0
    }

    func expandedHeight(_ state: GlyphActivityContentState) -> (total: CGFloat, parts: String) {
        expandedHeight(GlyphActivityViews(state: state, isStale: false))
    }

    func expandedHeight(_ views: GlyphActivityViews) -> (total: CGFloat, parts: String) {
        let sides = max(height(views.expandedLeading, width: Self.sideWidth),
                        height(views.expandedTrailing, width: Self.sideWidth))
        let centre = height(views.expandedCenter, width: Self.centreWidth)
        let bottom = height(views.expandedBottom, width: Self.bottomWidth)
        let top = max(Self.topInset + sides, centre > 0 ? Self.centreTop + centre : 0)
        return (top + bottom + Self.bottomInset, "sides \(sides), centre \(centre), bottom \(bottom)")
    }

    static func content(_ phase: TrackingState, statusLine: String) -> GlyphActivityContentState {
        GlyphActivityContentState(slots: [], phase: phase.rawValue, statusLine: statusLine,
                                  predictionState: "resolved", candidateCount: 1, expectedSlotCount: 5,
                                  hackID: 1, revision: 1, isProvisional: false)
    }

    static func layouts(now: Date) -> [(name: String, state: GlyphActivityContentState)] {
        let slot = GlyphActivityContentState.Slot(provenance: .observed, name: "advance", shape: "0568a975")
        var hack = content(.input, statusLine: "Your turn · draw the sequence")
        hack.slots = Array(repeating: slot, count: 5)
        hack.upcoming = [slot, slot]
        hack.inputSlotNumber = 2
        hack.countdown = IslandCountdown(portalEnds: [now.addingTimeInterval(7), now.addingTimeInterval(90)],
                                         droneEnd: now.addingTimeInterval(3000), isAlert: true)
        var gear = content(.inactive, statusLine: "Reading the drops")
        gear.gear = GearDropDisplay(state: .reading, hackID: 1, itemCount: 12, waitingCount: 2)
        gear.countdown = IslandCountdown(portalEnds: [now.addingTimeInterval(200)], droneEnd: nil)
        var after = content(.interrupted, statusLine: "Hack complete")
        after.hackOver = true
        after.countdown = IslandCountdown(portalEnds: (0..<6).map { now.addingTimeInterval(999 - Double($0) * 60) },
                                          droneEnd: now.addingTimeInterval(3599))
        var ready = after
        ready.countdown = IslandCountdown(portalEnds: (1..<6).map { now.addingTimeInterval(Double($0) * 60) },
                                          droneEnd: now.addingTimeInterval(3599), readyUntil: now.addingTimeInterval(3))
        var drone = after
        drone.countdown = IslandCountdown(portalEnds: [], droneEnd: now.addingTimeInterval(3599))
        let waiting = content(.inactive, statusLine: "Waiting for a Glyph hack")
        return [("hack", hack), ("gear", gear), ("countdown", after), ("ready", ready), ("drone", drone),
                ("waiting", waiting)]
    }

    @Test("Every expanded layout, during a hack, a gear read, a countdown, Ready, the drone and waiting, stays within the Island's 160 points")
    func withinTheIsland() {
        var lines: [String] = []
        for (name, state) in Self.layouts(now: .now) {
            let measured = expandedHeight(state)
            let line = "\(name): \(measured.total) points (\(measured.parts))"
            #expect(measured.total <= Self.maximumHeight, "\(line)")
            lines.append(line)
        }
        // Kept in the test results, for the margin each layout leaves.
        Attachment.record(lines.joined(separator: "\n"), named: "expanded-island-heights.txt")
    }

    /// A long cooldown's question alone, beside a short countdown, for a
    /// group (the longest question), and its answers.
    static func longCooldownLayouts(now: Date) -> [(name: String, state: GlyphActivityContentState)] {
        let end = now.addingTimeInterval(3130)
        let question = LongCooldownDisplay(phase: .asking, clusterID: "drone-1", kind: .drone, count: 1,
                                           firstEnd: end, lastEnd: end)
        var alone = content(.inactive, statusLine: "Waiting for a Glyph hack")
        alone.hackOver = true
        alone.longCooldown = question
        var beside = alone
        beside.countdown = IslandCountdown(portalEnds: [now.addingTimeInterval(118), now.addingTimeInterval(200)],
                                           droneEnd: nil)
        var group = alone
        group.longCooldown?.count = 3
        group.longCooldown?.lastEnd = end.addingTimeInterval(240)
        var set = beside
        set.longCooldown?.phase = .set
        set.longCooldown?.method = .alarm
        var notAllowed = alone
        notAllowed.longCooldown?.phase = .notSet
        notAllowed.longCooldown?.reason = .notAllowed
        var failed = notAllowed
        failed.longCooldown?.reason = .failed
        return [("question", alone), ("question beside a countdown", beside), ("question for a group", group),
                ("reminder set beside a countdown", set), ("reminder not allowed", notAllowed),
                ("reminder failed", failed)]
    }

    @Test("A long cooldown's question and its answers fit the expanded Island, and the compact and minimal boxes")
    func longCooldownFits() throws {
        var lines: [String] = []
        for (name, state) in Self.longCooldownLayouts(now: .now) {
            let views = GlyphActivityViews(island: state, isStale: false)
            let measured = expandedHeight(views)
            let line = "\(name): \(measured.total) points (\(measured.parts))"
            #expect(measured.total <= Self.maximumHeight, "\(line)")
            lines.append(line)
            #expect(height(views.expandedBottom, width: Self.bottomWidth) > 0, "\(name): nothing below the camera")
            let parts: [(String, CGImage?, CGSize)] = [
                ("compact leading", picture(views.compactLeading),
                 CGSize(width: GlyphActivityViews.compactLeadingSide, height: GlyphActivityViews.compactLeadingSide)),
                ("compact trailing", picture(views.compactTrailing),
                 CGSize(width: GlyphActivityViews.compactTimerWidth, height: GlyphActivityViews.compactTrailingSize.height)),
                ("minimal", picture(views.minimal),
                 CGSize(width: GlyphActivityViews.minimalTimerWidth, height: GlyphActivityViews.minimalSide)),
            ]
            for (part, image, box) in parts {
                let image = try #require(image, "\(name), \(part)")
                #expect(CGFloat(image.width) <= box.width * 2 && CGFloat(image.height) <= box.height * 2,
                        "\(name), \(part): \(image.width)x\(image.height) pixels in a \(box) point box")
                #expect(pixels(image).inked > 0, "\(name), \(part) is blank")
            }
        }
        Attachment.record(lines.joined(separator: "\n"), named: "long-cooldown-island-heights.txt")
    }

    /// How far right the picture's drawing reaches, in points at the
    /// picture's scale of 2.
    func inkRight(_ image: CGImage) -> CGFloat {
        let bytes = pixels(image).bytes
        let backdrop = pixels(picture(Color.clear.frame(width: 1, height: 1))).bytes
        guard backdrop.count >= 4, bytes.count == image.width * image.height * 4 else { return 0 }
        var right = 0
        for index in stride(from: 0, to: bytes.count, by: 4)
        where !bytes[index ..< index + 4].elementsEqual(backdrop[0 ..< 4]) {
            right = max(right, (index / 4) % image.width + 1)
        }
        return CGFloat(right) / 2
    }

    /// On an iPhone 17 Pro the Simplified Chinese "Portal burnout" was drawn
    /// under the camera and lost its last character. The English name is as wide.
    @Test("A caption beside the camera stays in its room at every text size, and one too wide is drawn as its symbol alone",
          arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility3])
    func captionBesideTheCamera(size: DynamicTypeSize) throws {
        let now = Date.now
        let room = GlyphActivityViews.captionWidthBesideCamera
        func leading(_ kind: CountdownKind) throws -> CGImage {
            var state = Self.content(.inactive, statusLine: "Waiting for a Glyph hack")
            state.hackOver = true
            let end = now.addingTimeInterval(3130)
            state.longCooldown = LongCooldownDisplay(phase: .asking, clusterID: "probe", kind: kind, count: 1,
                                                     firstEnd: end, lastEnd: end)
            let views = GlyphActivityViews(island: state, isStale: false)
            return try #require(picture(views.expandedLeading.dynamicTypeSize(size)), "\(kind)")
        }
        for kind in [CountdownKind.drone, .portal, .burnout] {
            let image = try leading(kind)
            #expect(CGFloat(image.width) <= room * 2, "\(kind): \(image.width) pixels wide")
            #expect(inkRight(image) <= room, "\(kind): drawn to \(inkRight(image)) points")
            #expect(pixels(image).inked > 0, "\(kind) is blank")
        }
        guard size == .large else { return }
        // At the default size "Drone" keeps its name; "Portal burnout" does
        // not fit beside its symbol and leaves the symbol.
        #expect(try inkRight(leading(.drone)) > 40, "Drone lost its name")
        #expect(try inkRight(leading(.burnout)) < 30, "Portal burnout kept a name that does not fit")
        var after = Self.content(.interrupted, statusLine: "Hack complete")
        after.hackOver = true
        after.countdown = IslandCountdown(portalEnds: [now.addingTimeInterval(200)], droneEnd: nil)
        let next = try #require(picture(GlyphActivityViews(island: after, isStale: false).expandedLeading))
        #expect(inkRight(next) > 40 && inkRight(next) <= room, "Next hack: drawn to \(inkRight(next)) points")
    }

    /// The bell beside a short countdown sits inside the leading box: the
    /// countdown's own boxes, and so its digits, are as they were.
    @Test("Beside a short countdown the question changes neither the countdown's trailing box nor the minimal Island")
    func bellKeepsCountdown() throws {
        let now = Date.now
        let layouts = Self.longCooldownLayouts(now: now)
        let beside = try #require(layouts.first { $0.name == "question beside a countdown" }?.state)
        var plain = beside
        plain.longCooldown = nil
        let with = GlyphActivityViews(island: beside, isStale: false)
        let without = GlyphActivityViews(island: plain, isStale: false)
        let trailing = try #require(picture(with.compactTrailing))
        let trailingPlain = try #require(picture(without.compactTrailing))
        #expect(trailing.width == trailingPlain.width && trailing.height == trailingPlain.height)
        let leading = try #require(picture(with.compactLeading))
        let leadingPlain = try #require(picture(without.compactLeading))
        #expect(leading.width == leadingPlain.width && leading.height == leadingPlain.height)
        #expect(pixels(leading).inked > pixels(leadingPlain).inked, "the bell is drawn")
        #expect(beside.compactShowsCountdown && plain.compactShowsCountdown)
    }

    /// The large clock sits in the bottom region, the Island's full width:
    /// in the centre region, between the camera's sides, the simulator cut
    /// it to "0:…" and dropped the bar below it.
    @Test("After a hack the large clock and the bar are in the bottom region, and the centre is empty")
    func clockBelowTheCamera() {
        let now = Date.now
        for (name, state) in Self.layouts(now: now) where ["countdown", "ready", "drone"].contains(name) {
            let views = GlyphActivityViews(state: state, isStale: false)
            #expect(height(views.expandedCenter, width: Self.centreWidth) == 0, "\(name)")
            // The 64-point clock's line and the 12-point bar.
            #expect(height(views.expandedBottom, width: Self.bottomWidth) >= 64 + 12, "\(name)")
        }
    }

    // MARK: - Show on the Island: Countdown only

    /// Drawn behind every picture. ImageRenderer can hand back a buffer it
    /// filled earlier at the same size without clearing it: a view that
    /// draws nothing then showed the "0/?" rendered just before it. An
    /// opaque backdrop overwrites the whole buffer.
    static let backdrop = Color(red: 1, green: 0, blue: 1)

    /// The view at its own size, at the screen's scale of 2, as the Island
    /// is drawn on a phone, over the backdrop.
    func picture(_ view: some View, width: CGFloat? = nil) -> CGImage? {
        let renderer = ImageRenderer(content: view.frame(width: width).background(Self.backdrop))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = 2
        return renderer.cgImage
    }

    /// The picture's pixels, and how many differ from the backdrop's.
    func pixels(_ image: CGImage?) -> (bytes: [UInt8], inked: Int) {
        let bytes = rgba(image)
        let backdrop = rgba(picture(Color.clear.frame(width: 1, height: 1)))
        guard backdrop.count >= 4 else { return (bytes, 0) }
        let inked = stride(from: 0, to: bytes.count, by: 4)
            .filter { !bytes[$0 ..< $0 + 4].elementsEqual(backdrop[0 ..< 4]) }.count
        return (bytes, inked)
    }

    private func rgba(_ image: CGImage?) -> [UInt8] {
        guard let image else { return [] }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? bytes : []
    }

    /// Countdown only with the floating window open, during a hack: with
    /// portal countdowns and the drone, with the drone alone, and with
    /// nothing counting down.
    static func countdownOnlyLayouts(now: Date) -> [(name: String, state: GlyphActivityContentState)] {
        let layouts = Self.layouts(now: now)
        guard var hack = layouts.first(where: { $0.name == "hack" })?.state else { return [] }
        hack.islandCountdownOnly = true
        var drone = hack
        drone.countdown = IslandCountdown(portalEnds: [], droneEnd: now.addingTimeInterval(3599))
        var plain = hack
        plain.countdown = nil
        return [("hack, countdown only", hack), ("hack, drone alone, countdown only", drone),
                ("hack, nothing counting down, countdown only", plain)]
    }

    @Test("Countdown only during a hack: every Island presentation fits its region, and only the calm compact Island's right side is empty")
    func countdownOnlyFits() throws {
        var lines: [String] = []
        for (name, state) in Self.countdownOnlyLayouts(now: .now) {
            let views = GlyphActivityViews(island: state, isStale: false)
            let measured = expandedHeight(views)
            let line = "\(name): \(measured.total) points (\(measured.parts))"
            #expect(measured.total <= Self.maximumHeight, "\(line)")
            lines.append(line)
            let expandedInk = [pixels(picture(views.expandedLeading, width: Self.sideWidth)).inked,
                               pixels(picture(views.expandedCenter, width: Self.centreWidth)).inked,
                               pixels(picture(views.expandedBottom, width: Self.bottomWidth)).inked]
            #expect(expandedInk.reduce(0, +) > 0, "\(name): the expanded Island is blank")
            // The compact and minimal regions keep their fixed boxes, the
            // widest being the countdown's clock.
            let parts: [(String, CGImage?, CGSize)] = [
                ("compact leading", picture(views.compactLeading),
                 CGSize(width: GlyphActivityViews.compactLeadingSide, height: GlyphActivityViews.compactLeadingSide)),
                ("compact trailing", picture(views.compactTrailing),
                 CGSize(width: GlyphActivityViews.compactTimerWidth, height: GlyphActivityViews.compactTrailingSize.height)),
                ("minimal", picture(views.minimal),
                 CGSize(width: GlyphActivityViews.minimalTimerWidth, height: GlyphActivityViews.minimalSide)),
            ]
            for (part, image, box) in parts {
                let image = try #require(image, "\(name), \(part)")
                #expect(CGFloat(image.width) <= box.width * 2 && CGFloat(image.height) <= box.height * 2,
                        "\(name), \(part): \(image.width)x\(image.height) pixels in a \(box) point box")
                let calmSide = state.countdown == nil && part == "compact trailing"
                #expect((pixels(image).inked > 0) == !calmSide,
                        "\(name), \(part): \(calmSide ? "must be empty" : "is blank")")
            }
        }
        Attachment.record(lines.joined(separator: "\n"), named: "countdown-only-island-heights.txt")
    }

    /// Without a countdown nothing is timer driven, so the pictures can be
    /// compared pixel for pixel.
    @Test("Countdown only during a hack with nothing counting down: compact and minimal keep only the idle mark, and the expanded Island says the Glyphs are in the floating window")
    func countdownOnlyCalmIsland() throws {
        let hidden = try #require(Self.countdownOnlyLayouts(now: .now).last?.state)
        // As a snapshot leaves it once the hack is over: no slots, no count.
        var between = Self.content(.interrupted, statusLine: "Waiting for a Glyph hack")
        between.hackOver = true
        between.expectedSlotCount = nil
        let waiting = GlyphActivityViews(island: between, isStale: false)
        // A hack still only seen, not confirmed, is as calm.
        var provisional = hidden
        provisional.isProvisional = true
        for (label, state) in [("confirmed", hidden), ("provisional", provisional)] {
            let island = GlyphActivityViews(island: state, isStale: false)
            let same: [(String, CGImage?, CGImage?)] = [
                ("compact leading", picture(island.compactLeading), picture(waiting.compactLeading)),
                ("minimal", picture(island.minimal), picture(waiting.minimal)),
                ("expanded leading", picture(island.expandedLeading, width: Self.sideWidth),
                 picture(waiting.expandedLeading, width: Self.sideWidth)),
            ]
            for (part, shown, expected) in same {
                #expect(pixels(shown).bytes == pixels(expected).bytes, "\(label), \(part): the idle mark")
            }
            #expect(island.keylineColour == waiting.keylineColour, "\(label)")
            // No "0/?": the right side is empty, in the box the count had, so
            // the Island does not change size.
            let trailing = try #require(picture(island.compactTrailing), "\(label)")
            let count = try #require(picture(waiting.compactTrailing), "\(label)")
            #expect(pixels(trailing).inked == 0, "\(label): compact trailing")
            #expect(trailing.width == count.width && trailing.height == count.height, "\(label)")
            // The line, in the bottom region at the Island's full width.
            #expect(pixels(picture(island.expandedCenter, width: Self.centreWidth)).inked == 0, "\(label)")
            let bottom = height(island.expandedBottom, width: Self.bottomWidth)
            #expect(bottom == fullHeight("Glyphs shown in floating window", width: Self.bottomWidth),
                    "\(label): the whole line")
        }
        // The default draws the hack's badge and tiles there instead.
        var plain = hidden
        plain.islandCountdownOnly = nil
        let glyphs = GlyphActivityViews(island: plain, isStale: false)
        #expect(pixels(picture(glyphs.compactLeading)).bytes != pixels(picture(waiting.compactLeading)).bytes)
        #expect(pixels(picture(glyphs.expandedBottom, width: Self.bottomWidth)).bytes
                != pixels(picture(waiting.expandedBottom, width: Self.bottomWidth)).bytes)
    }

    /// The source tree, for the widget's catalog; the test is skipped where
    /// there is no checkout.
    nonisolated static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    nonisolated static var widgetCatalog: URL { app.appendingPathComponent("Widget/Localizable.xcstrings") }
    nonisolated static var checkoutAvailable: Bool { FileManager.default.fileExists(atPath: widgetCatalog.path) }

    /// The line in English and its three translations, from the widget's catalog.
    static func floatingWindowLineTexts() throws -> [(String, String)] {
        let key = "Glyphs shown in floating window"
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: widgetCatalog)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: [String: Any]])
        let entry = try #require(strings[key], "'\(key)' is missing from the widget catalog")
        let localizations = entry["localizations"] as? [String: Any] ?? [:]
        var texts = [("en", key)]
        for language in ["ja", "zh-Hans", "zh-Hant"] {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            texts.append((language, try #require(unit?["value"] as? String, "\(language)")))
        }
        return texts
    }

    /// The text's height with every line it needs, in the line's font.
    func fullHeight(_ text: String, width: CGFloat) -> CGFloat {
        height(Text(verbatim: text).font(GlyphActivityViews.floatingWindowLineFont)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true), width: width)
    }

    /// The bottom region as the 402-point simulator measured it, as it would
    /// be on a 393-point iPhone, its Island 9 points narrower, and a margin.
    static let lineWidths: [CGFloat] = [bottomWidth, bottomWidth - 9, 300]

    @Test("The floating window line is shown whole, in English, Japanese and both Chinese, at the Island's widths",
          .enabled(if: checkoutAvailable))
    func floatingWindowLineWhole() throws {
        let leading = height(GlyphActivityViews(island: try #require(Self.countdownOnlyLayouts(now: .now).last?.state),
                                                isStale: false).expandedLeading, width: Self.sideWidth)
        var lines: [String] = []
        for (language, text) in try Self.floatingWindowLineTexts() {
            for width in Self.lineWidths {
                let shown = height(GlyphActivityViews.floatingWindowLine(Text(verbatim: text)), width: width)
                let full = fullHeight(text, width: width)
                let total = Self.topInset + leading + shown + Self.bottomInset
                let line = "\(language) at \(width): \(shown) of \(full) points, Island \(total)"
                #expect(shown > 0 && shown == full, "\(line): cut short")
                #expect(total <= Self.maximumHeight, "\(line)")
                lines.append(line)
            }
        }
        Attachment.record(lines.joined(separator: "\n"), named: "floating-window-line.txt")
    }

    @Test("The Lock Screen draws the full content in both modes, pixel for pixel")
    func lockScreenSameInBothModes() throws {
        for (name, plain) in Self.layouts(now: .now) where ["hack", "gear", "waiting"].contains(name) {
            // Timers move between two pictures; compare the content without them.
            var full = plain
            full.countdown = nil
            var hidden = full
            hidden.islandCountdownOnly = true
            let width: CGFloat = 360
            let shown = pixels(picture(GlyphActivityViews(state: hidden, isStale: false).lockScreen, width: width))
            let expected = pixels(picture(GlyphActivityViews(state: full, isStale: false).lockScreen, width: width))
            #expect(shown.inked > 0, "\(name)")
            #expect(shown.bytes == expected.bytes, "\(name)")
        }
    }
}
