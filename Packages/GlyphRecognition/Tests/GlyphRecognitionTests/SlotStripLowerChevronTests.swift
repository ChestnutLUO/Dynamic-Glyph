import Foundation
import Testing
import GlyphCoreCxx
import GlyphRecognitionImages
@testable import GlyphRecognition

/// Positive and negative tests for the top-down fixed-grid lower-chevron
/// slot-strip fallback (`SlotStripReader.lowerChevronReading` and its C++
/// twin on RGB and NV12).
@Suite("Slot strip fixed-grid lower-chevron fallback")
struct SlotStripLowerChevronTests {
    private func band(_ path: String) throws -> FrameTopBand {
        try CxxSlotStripTests.band(ReferenceData.fixturesDirectory.appendingPathComponent(path))
    }

    private func paintRect(in band: FrameTopBand, xs: Range<Int>, ys: Range<Int>, rgb: (UInt8, UInt8, UInt8)) throws
        -> FrameTopBand {
        var pixels = band.image.pixels
        let width = band.image.width
        let height = band.image.height
        for y in max(0, ys.lowerBound)..<min(height, ys.upperBound) {
            for x in max(0, xs.lowerBound)..<min(width, xs.upperBound) {
                let offset = (y * width + x) * 3
                pixels[offset] = rgb.0
                pixels[offset + 1] = rgb.1
                pixels[offset + 2] = rgb.2
            }
        }
        return FrameTopBand(image: try ColorImage(width: width, height: height, pixels: pixels),
                            frameHeight: band.frameHeight)
    }

    private func assertBothArmsMatch(_ band: FrameTopBand, expectedCount: Int, expectedHighlight: Int?,
                                     expectedTimer: Bool, _ label: String,
                                     sourceLocation: SourceLocation = #_sourceLocation) throws {
        let swift = try SlotStripReader().read(band).get()
        let cxx = CxxSlotStripTests.readCxx(band)
        #expect(swift.slotCount == expectedCount, Comment(rawValue: label), sourceLocation: sourceLocation)
        #expect(swift.highlightedIndex == expectedHighlight, Comment(rawValue: label), sourceLocation: sourceLocation)
        #expect(swift.hasInputTimerBar == expectedTimer, Comment(rawValue: label), sourceLocation: sourceLocation)
        #expect(swift.isPartlyCovered, Comment(rawValue: label), sourceLocation: sourceLocation)
        #expect(cxx.reading.status == GC_SLOT_OK, Comment(rawValue: label), sourceLocation: sourceLocation)
        CxxSlotStripTests.expectEqual(cxx.reading, swift, label, sourceLocation: sourceLocation)
    }

    @Test("Stuck PiP corner buttons on the upper strip edge do not block 4-slot or 5-slot recognition on either arm")
    func pipCornerButtonsRescued() throws {
        // Reproduces a field report: two ~16 px bright grey/white
        // PiP close/restore buttons sitting just inside the edge zone near the
        // upper edge of the strip (causing primary 1D projection to fail with
        // inconsistentMarkerWidths).
        let fourCases: [(String, Int, Bool)] = [
            ("Phases/field-00443.png", 0, false),
            ("Phases/field-00456.png", 1, false),
            ("Phases/field-00472.png", 3, false),
            ("Phases/field-00492.png", 0, true),
        ]
        for (file, highlight, timer) in fourCases {
            var polluted = try band(file)
            // Two ~16x16 white/grey buttons sitting at x=50..66 and x=537..553, y=140..156.
            polluted = try paintRect(in: polluted, xs: 50..<66, ys: 140..<156, rgb: (215, 215, 220))
            polluted = try paintRect(in: polluted, xs: 537..<553, ys: 140..<156, rgb: (215, 215, 220))
            try assertBothArmsMatch(polluted, expectedCount: 4, expectedHighlight: highlight,
                                    expectedTimer: timer, "\(file) + PiP corner buttons")
        }

        let fiveCases: [(String, Int?, Bool)] = [
            ("Recording/sample-25150.png", nil, false),
            ("Recording/sample-25500.png", 0, false),
            ("Recording/sample-26300.png", 2, false),
            ("Recording/sample-27100.png", 4, false),
            ("Recording/sample-28550.png", 0, true),
        ]
        for (file, highlight, timer) in fiveCases {
            var polluted = try band(file)
            polluted = try paintRect(in: polluted, xs: 36..<52, ys: 140..<156, rgb: (215, 215, 220))
            polluted = try paintRect(in: polluted, xs: 551..<567, ys: 140..<156, rgb: (215, 215, 220))
            try assertBothArmsMatch(polluted, expectedCount: 5, expectedHighlight: highlight,
                                    expectedTimer: timer, "\(file) + PiP corner buttons")
        }
    }

    @Test("Side clutter even in the lower half outside the hexagon grid does not break 4-slot recognition")
    func lowerHalfSideClutterIgnored() throws {
        var polluted = try band("Phases/field-00443.png")
        // An AssistiveTouch-like bright grey badge sitting in the lower half at x=40..64, y=185..215
        // (well outside slot 0's left wall at x≈118).
        polluted = try paintRect(in: polluted, xs: 40..<64, ys: 185..<215, rgb: (210, 210, 215))
        try assertBothArmsMatch(polluted, expectedCount: 4, expectedHighlight: 0,
                                expectedTimer: false, "lower-half side badge")
    }

    @Test("Any foreign overlay covering the upper half down to the midline still lets the lower half read")
    func foreignUpperHalfOverlayRescued() throws {
        let base = try band("Phases/field-00456.png")
        // Bright white foreign banner/PiP covering rows 100..<178 (above midline ~185),
        // narrower than bannerMinimumRowCoverage so the old banner rule won't trigger.
        let partialBright = try paintRect(in: base, xs: 90..<510, ys: 100..<178, rgb: (230, 230, 235))
        try assertBothArmsMatch(partialBright, expectedCount: 4, expectedHighlight: 1,
                                expectedTimer: false, "foreign partial-width upper overlay")
    }

    @Test("Filled interiors, deep occlusions past midline, and non-hack screens are still rejected on both arms")
    func negativeCasesStayRejected() throws {
        // 1. Filling the hollow interiors of real hexagons with bright light fails the hollow-interior check.
        let base = try band("Phases/field-00443.png")
        var filled = base
        for i in 0..<4 {
            let cx = Int((0.5 + (Double(i) - 1.5) * 0.16) * Double(base.image.width))
            filled = try paintRect(in: filled, xs: (cx - 18)..<(cx + 18), ys: 185..<212, rgb: (180, 180, 190))
        }
        // Also pollute the top so primary read fails and fallback is tested directly.
        filled = try paintRect(in: filled, xs: 50..<66, ys: 140..<156, rgb: (215, 215, 220))
        #expect(throws: SlotStripRejection.self) { try SlotStripReader().read(filled).get() }
        #expect(CxxSlotStripTests.readCxx(filled).reading.status != GC_SLOT_OK)

        // 2. Deep occlusion down to row 198 (cutting away the lower vertical walls) is rejected.
        let deepCover = try paintRect(in: base, xs: 20..<583, ys: 100..<198, rgb: (30, 32, 40))
        #expect(throws: SlotStripRejection.self) { try SlotStripReader().read(deepCover).get() }
        #expect(CxxSlotStripTests.readCxx(deepCover).reading.status != GC_SLOT_OK)

        // 3. Real non-hack screens never false-positive.
        for path in ["Results/three-final.png", "PortalLevel/portal-l8.png", "PortalLevel/map-drop.png",
                     "Gear/four-base.png", "Covered/window-00407.png", "WindowEdge/edge-00088.png"] {
            let b = try band(path)
            #expect(throws: SlotStripRejection.self, Comment(rawValue: path)) { try SlotStripReader().read(b).get() }
            #expect(CxxSlotStripTests.readCxx(b).reading.status != GC_SLOT_OK, Comment(rawValue: path))
        }
    }
}
