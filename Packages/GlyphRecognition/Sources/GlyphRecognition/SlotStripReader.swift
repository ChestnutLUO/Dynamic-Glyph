/// What the row of slot indicators shows, independent of any shape matching.
///
/// This is the evidence that makes a presented sequence collectable: the number
/// of indicators is the sequence length, and the single gold indicator is the
/// slot the game is currently on. A change of highlight is a *verified*
/// boundary in a way that a blank frame or an elapsed timer is not.
public struct SlotStripReading: Sendable, Equatable {
    /// Number of indicators, always within `SequenceTable.maximumLength`.
    public let slotCount: Int
    /// The highlighted indicator, if exactly one is highlighted. Nil means the
    /// strip is present but nothing is selected yet, which is what the screen
    /// shows between the header appearing and the first Glyph.
    public let highlightedIndex: Int?
    /// Indicator centres, as fractions of the frame width, left to right.
    public let markerCentersX: [Double]
    /// The player-input countdown bar is drawn. Corroborating evidence only:
    /// the header text is what names the phase.
    public let hasInputTimerBar: Bool
    /// The tops of the indicators were hidden by a banner, a thin window or
    /// our own window's lower edge, and the row was read from what showed
    /// below its edge.
    public let isPartlyCovered: Bool

    public init(slotCount: Int, highlightedIndex: Int?, markerCentersX: [Double], hasInputTimerBar: Bool,
                isPartlyCovered: Bool = false) {
        self.slotCount = slotCount
        self.highlightedIndex = highlightedIndex
        self.markerCentersX = markerCentersX
        self.hasInputTimerBar = hasInputTimerBar
        self.isPartlyCovered = isPartlyCovered
    }
}

/// Why a strip could not be read. Reported rather than collapsed into nil so a
/// log can distinguish "no strip on this screen" from "a strip we distrust".
public enum SlotStripRejection: String, Sendable, Equatable, Error {
    case bandUnavailable
    case noMarkers
    case tooManyMarkers
    case unevenSpacing
    case inconsistentMarkerWidths
    case multipleHighlights
    case incompleteMarkerHeight
    case incompleteStrip
    /// The lower edge of something, such as the floating window, crosses the
    /// strip: the indicators are hidden rather than absent.
    case coveredByOverlay
}

/// Finds the hexagonal slot indicators by colour.
///
/// Colour is load-bearing and cannot be recovered from the luminance the shape
/// recognizer uses: the indicators are pale violet outlines and the selected
/// one is gold, and both are bright. The thresholds below separate the two
/// populations cleanly on every fixture — a selected indicator contributes
/// ~1900 gold and 0 violet pixels, an unselected one ~1000 violet and 0 gold.
public struct SlotStripReader: Sendable {
    public let layout: GameUILayout

    public init(layout: GameUILayout = GameUILayout()) {
        self.layout = layout
    }

    static func isGold(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Bool {
        red > 150 && green > 90 && blue < 110 && Int(red) - Int(blue) > 70
    }

    static func isViolet(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Bool {
        blue > 110 && blue >= red && blue >= green
    }

    public func read(_ band: FrameTopBand) -> Result<SlotStripReading, SlotStripRejection> {
        var cover: SlotStripWindowCover?
        var rowBelowEdgePossible = false
        var sawTopOverlay = false
        let primary = read(band, belowOverlay: nil, windowEdge: nil, gatesEdgeSearch: true, findsCover: false,
                           cover: &cover, rowBelowEdgePossible: &rowBelowEdgePossible, sawTopOverlay: &sawTopOverlay)
        if case .failure(let rejection) = primary, shouldAttemptLowerChevron(rejection, sawTopOverlay: sawTopOverlay),
           let fallback = lowerChevronReading(band) {
            return .success(fallback)
        }
        return primary
    }

    /// The reading, and when it failed because our own floating window
    /// covers one side of the row, what still shows beside the window.
    public func observe(_ band: FrameTopBand) -> SlotStripObservation {
        observe(band, gatesEdgeSearch: true)
    }

    /// `observe(_:)`, or with `gatesEdgeSearch` false, searching for our
    /// window's lower edge even where `couldReadBelowWindowEdge` rules out a
    /// row: the tests' proof that the gate changes no reading.
    func observe(_ band: FrameTopBand, gatesEdgeSearch: Bool) -> SlotStripObservation {
        var cover: SlotStripWindowCover?
        var rowBelowEdgePossible = false
        var sawTopOverlay = false
        var reading = read(band, belowOverlay: nil, windowEdge: nil, gatesEdgeSearch: gatesEdgeSearch,
                           findsCover: true, cover: &cover, rowBelowEdgePossible: &rowBelowEdgePossible,
                           sawTopOverlay: &sawTopOverlay)
        if case .failure(let rejection) = reading, shouldAttemptLowerChevron(rejection, sawTopOverlay: sawTopOverlay),
           let fallback = lowerChevronReading(band) {
            reading = .success(fallback)
            cover = nil
        }
        return SlotStripObservation(reading: reading, cover: cover)
    }

    /// Cheap gate before running `lowerChevronReading`: skip immediately when
    /// the band is unavailable or when a clean full-band scan with no overlay
    /// cut already proved zero marker columns exist (the vast majority of
    /// non-hack map/portal frames).
    private func shouldAttemptLowerChevron(_ rejection: SlotStripRejection, sawTopOverlay: Bool) -> Bool {
        guard rejection != .bandUnavailable else { return false }
        if rejection == .noMarkers && !sawTopOverlay { return false }
        return true
    }

    /// `windowEdge`, set only with `belowOverlay`, is our own window's lower
    /// edge (`windowLowerEdge`): per column, the first row read. A read below
    /// `belowOverlay` without `windowEdge` that gets as far as segmenting
    /// markers sets `rowBelowEdgePossible` (`couldReadBelowWindowEdge`);
    /// otherwise it is left false.
    private func read(_ band: FrameTopBand, belowOverlay: Int?, windowEdge: [Int]?, gatesEdgeSearch: Bool,
                      findsCover: Bool, cover: inout SlotStripWindowCover?,
                      rowBelowEdgePossible: inout Bool, sawTopOverlay: inout Bool)
        -> Result<SlotStripReading, SlotStripRejection> {
        let stripRows = band.rows(layout.slotStripTop, layout.slotStripBottom)
        guard !stripRows.isEmpty else { return .failure(.bandUnavailable) }
        let image = band.image
        let width = image.width
        let litRows = litRowsFromTop(band, in: stripRows)
        let firstVisibleRow = firstRowBelowBanner(litRowsFromTop: litRows, band: band)
        if firstVisibleRow != nil { sawTopOverlay = true }
        // A banner reaching the bottom hides the strip; it does not establish
        // that the game's indicators disappeared.
        guard (firstVisibleRow ?? stripRows.lowerBound) < stripRows.upperBound else {
            return .failure(.coveredByOverlay)
        }
        let firstRow = max(firstVisibleRow ?? stripRows.lowerBound, belowOverlay ?? stripRows.lowerBound)
        guard firstRow < stripRows.upperBound else { return .failure(.coveredByOverlay) }
        let rows = firstRow..<stripRows.upperBound

        // The game's indicators never light a whole row. A row that is, below
        // any banner, is the lower edge of a window over the indicators --
        // including a run at the very top of the strip too short to be a
        // banner: a window ending just above the strip lays its border across
        // the indicator tips, and every status colour of our own window's
        // edge passes as indicator violet or gold.
        let wholeRow = Int((layout.bannerMinimumRowCoverage * Double(width)).rounded(.up))
        var goldColumns = [Int](repeating: 0, count: width)
        var violetColumns = [Int](repeating: 0, count: width)
        var firstRows = [Int](repeating: image.height, count: width)
        var lastRows = [Int](repeating: -1, count: width)
        var litColumns = [Int](repeating: 0, count: width)
        var lastCoveredRow: Int?
        for y in rows {
            var lit = 0
            for x in 0..<width {
                let (r, g, b) = image[x, y]
                if max(r, max(g, b)) < 60 { continue }
                lit += 1
                if let windowEdge, y < windowEdge[x] { continue }
                litColumns[x] += 1
                if Self.isGold(r, g, b) { goldColumns[x] += 1 }
                else if Self.isViolet(r, g, b) { violetColumns[x] += 1 }
                else { continue }
                firstRows[x] = min(firstRows[x], y)
                lastRows[x] = max(lastRows[x], y)
            }
            if lit >= wholeRow { lastCoveredRow = y }
        }

        if let lastCoveredRow {
            sawTopOverlay = true
            // A thin PiP can end just inside the strip, leaving almost the
            // whole indicator row visible. Discard its border and shadow, then
            // require the ordinary full-height, count and geometry checks on
            // what remains. Never read the window's own glyphs as indicators.
            guard belowOverlay == nil else { return .failure(.coveredByOverlay) }
            let firstUncoveredRow = lastCoveredRow + 1 + layout.bannerEdgeTolerance(frameHeight: band.frameHeight)
            // An edge confined to the strip's first rows reaches no further
            // than the indicator tips, so it is not what hid anything missing
            // below it. Calling that covered would warn the player to move a
            // window that is out of the way, on every screen without a strip.
            let endsAtStripTop = lastCoveredRow < stripRows.lowerBound + litRows
            var rowBelowEdgePossible = false
            var ignoredOverlay = false
            switch read(band, belowOverlay: firstUncoveredRow, windowEdge: nil, gatesEdgeSearch: gatesEdgeSearch,
                        findsCover: false, cover: &cover, rowBelowEdgePossible: &rowBelowEdgePossible,
                        sawTopOverlay: &ignoredOverlay) {
            case .success(let reading): return .success(reading)
            case .failure(let rejection):
                // Our own window's lower edge across the strip cuts every
                // indicator by the same curved edge, as a banner does with a
                // straight one. Only when the row fails the thin-window rule,
                // so that every row read today reads the same, and only when
                // what showed below that rule's cut could still hold a row. A
                // read below the cut that stopped before segmenting, at
                // another whole lit row, left that false: the traced read
                // shares those rows and would stop there too.
                var unused = false
                if rowBelowEdgePossible || !gatesEdgeSearch,
                   let windowEdge = windowLowerEdge(band, lastCoveredRow: lastCoveredRow),
                   case .success(let reading) = read(band, belowOverlay: firstUncoveredRow, windowEdge: windowEdge,
                                                     gatesEdgeSearch: gatesEdgeSearch, findsCover: false,
                                                     cover: &cover, rowBelowEdgePossible: &unused,
                                                     sawTopOverlay: &ignoredOverlay) {
                    return .success(reading)
                }
                return .failure(endsAtStripTop ? rejection : .coveredByOverlay)
            }
        }

        if belowOverlay != nil, windowEdge == nil {
            rowBelowEdgePossible = couldReadBelowWindowEdge(gold: goldColumns, violet: violetColumns,
                                                            firstRows: firstRows, lastRows: lastRows)
        }

        // An object at the left or right edge, such as a tucked window's grey
        // tab, is set aside rather than distrusted as a misread indicator.
        // It covers nothing a strip needs. A run that also takes in an
        // indicator reaches as far in as the indicator, so it is kept.
        let edge = layout.slotEdgeColumns(frameWidth: width, maximumSlots: SequenceTable.maximumLength)
        func isEdgeObject(_ run: ClosedRange<Int>) -> Bool {
            (run.lowerBound < edge.margin && run.upperBound < edge.zone)
                || (run.upperBound >= width - edge.margin && run.lowerBound >= width - edge.zone)
        }
        var markers: [StripMarker] = []
        var start: Int?
        var gold = 0, violet = 0
        for x in 0...width {
            let on = x < width && goldColumns[x] + violetColumns[x] >= layout.slotMarkerMinimumColumnHits
            if on {
                if start == nil { start = x; gold = 0; violet = 0 }
                gold += goldColumns[x]; violet += violetColumns[x]
            } else if let first = start {
                if !isEdgeObject(first...(x - 1)) {
                    markers.append(StripMarker(range: first...(x - 1), gold: gold, violet: violet))
                }
                start = nil
            }
        }

        let reading = fullReading(band, markers: markers, firstRows: firstRows, lastRows: lastRows,
                                  belowOverlay: belowOverlay, windowEdge: windowEdge, firstVisibleRow: firstVisibleRow)
        // Our own window over one side of the row breaks the full reading
        // with its own ring and content. Only then, and only with no banner
        // or window edge across the strip, is what shows beside it read.
        if findsCover, case .failure = reading, !markers.isEmpty, belowOverlay == nil, firstVisibleRow == nil {
            cover = windowCover(band, rows: rows, litColumns: litColumns, markers: markers,
                                firstRows: firstRows, lastRows: lastRows)
        }
        return reading
    }

    /// The ordinary checks on the segmented markers: width, count, height,
    /// spacing, centring and a single highlight.
    private func fullReading(_ band: FrameTopBand, markers: [StripMarker], firstRows: [Int], lastRows: [Int],
                             belowOverlay: Int?, windowEdge: [Int]?, firstVisibleRow: Int?)
        -> Result<SlotStripReading, SlotStripRejection> {
        let image = band.image
        let width = image.width
        let minimumWidth = layout.slotMarkerMinimumWidth * Double(width)
        let maximumWidth = layout.slotMarkerMaximumWidth * Double(width)
        let sized = markers.filter {
            let w = Double($0.range.count)
            return w >= minimumWidth && w <= maximumWidth
        }
        guard !sized.isEmpty else { return .failure(markers.isEmpty ? .noMarkers : .inconsistentMarkerWidths) }
        // Every marker that survived the width filter must be a slot: a strip
        // with one indicator rejected as too wide is a misread, not a shorter
        // sequence, so demand that nothing was dropped.
        guard sized.count == markers.count else { return .failure(.inconsistentMarkerWidths) }
        guard sized.count <= SequenceTable.maximumLength else { return .failure(.tooManyMarkers) }

        let edgeTolerance = layout.bannerEdgeTolerance(frameHeight: band.frameHeight)
        let markerExtents = sized.map { marker in
            (top: marker.range.map { firstRows[$0] }.min() ?? image.height,
             bottom: marker.range.map { lastRows[$0] }.max() ?? -1,
             width: marker.range.count,
             reachesWindowEdge: windowEdge.map { edge in
                 marker.range.contains { firstRows[$0] <= edge[$0] + edgeTolerance }
             } ?? false)
        }
        // A strip under PiP must retain nearly the full marker height. Reading
        // only the bottom fragments could otherwise silently shorten the row.
        // Below a banner every marker is cut by the same straight edge, so a
        // marker may instead run up to that edge, provided enough of it shows
        // to have kept its full width. Below our own window's lower edge the
        // same holds, with the edge traced column by column.
        guard markerExtents.allSatisfy({ extent in
            let height = Double(extent.bottom - extent.top + 1)
            if height >= Double(extent.width) * 0.8 { return true }
            if windowEdge != nil {
                return extent.reachesWindowEdge && height >= Double(extent.width) * layout.coveredMarkerMinimumHeight
            }
            guard belowOverlay == nil, let firstVisibleRow else { return false }
            return extent.top <= firstVisibleRow + edgeTolerance
                && height >= Double(extent.width) * layout.coveredMarkerMinimumHeight
        }) else {
            return .failure(.incompleteMarkerHeight)
        }

        let centers = sized.map { (Double($0.range.lowerBound) + Double($0.range.upperBound)) / 2 }
        if sized.count >= 3 {
            let pitches = zip(centers, centers.dropFirst()).map { $1 - $0 }
            let mean = pitches.reduce(0, +) / Double(pitches.count)
            guard mean > 0, pitches.allSatisfy({ abs($0 - mean) <= mean * layout.slotPitchTolerance }) else {
                return .failure(.unevenSpacing)
            }
        }

        // The complete row is centred on the screen at a fixed pitch. Merely
        // counting remaining markers would turn four slots with the first two
        // covered into a supposedly verified two-slot sequence. A level 1
        // portal's hack has one Glyph: its lone indicator must sit at the
        // centre, which no marker left over from a longer row does.
        let midpoint = Double(centers.count - 1) / 2
        guard centers.enumerated().allSatisfy({ index, center in
            let expected = 0.5 + (Double(index) - midpoint) * layout.slotCenterPitch
            return abs(center / Double(width) - expected) <= layout.slotCenterTolerance
        }) else { return .failure(.incompleteStrip) }

        let highlights = sized.indices.filter { sized[$0].gold > sized[$0].violet }
        guard highlights.count <= 1 else { return .failure(.multipleHighlights) }

        // Below a window's edge the indicators were cut only if they run up to
        // it; an edge that merely touches the top of the strip hid nothing.
        let cutBelowWindow = belowOverlay.map { cut in markerExtents.contains { $0.top <= cut } } ?? false
        return .success(SlotStripReading(
            slotCount: sized.count,
            highlightedIndex: highlights.first,
            markerCentersX: centers.map { $0 / Double(width) },
            hasInputTimerBar: hasTimerBar(band),
            isPartlyCovered: firstVisibleRow != nil || cutBelowWindow || windowEdge != nil))
    }

    /// Top-down fixed-grid lower-chevron fallback used only when the primary
    /// full-strip read fails (for example when PiP system buttons, a shifted
    /// overlay, a notification banner, or an edge tab pollutes the strip band).
    ///
    /// All geometry is derived from `layout` (`slotStripTop`, `slotStripBottom`,
    /// `slotCenterPitch`) and regular pointed-top hexagon ratios (`tan 30°`).
    /// A cheap per-slot pre-check (center dark + vertical-wall marker presence)
    /// and interior-first / vertical-wall early exits reject non-hack frames
    /// without running the 7-baseline contour sweep.
    private func lowerChevronReading(_ band: FrameTopBand) -> SlotStripReading? {
        let stripRows = band.rows(layout.slotStripTop, layout.slotStripBottom)
        let image = band.image
        let width = image.width
        let bandHeight = image.height
        let frameHeight = band.frameHeight
        let stripSpan = layout.slotStripBottom - layout.slotStripTop
        guard !stripRows.isEmpty, width >= 60, bandHeight > 0, frameHeight > 0,
              stripSpan > 0, layout.slotCenterPitch > 0 else { return nil }

        // Regular hexagon geometry derived from `GameUILayout`:
        // - half-width = 0.40 * slotCenterPitch * width (0.064 * W at 0.16 pitch)
        // - V-chevron drop = halfW * tan(30°); lower vertical wall = 0.80 * chevronDrop
        // - bottom vertex baseline spans the lowest 1.5%..10% of the strip band
        let halfW = layout.slotCenterPitch * 0.40 * Double(width)
        let chevronDrop = halfW * 0.57735
        let sideDrop = chevronDrop * 0.80
        let radius = max(2, width / 160)
        let halfPitch = layout.slotCenterPitch * 0.5
        let yTipMin = (layout.slotStripBottom - 0.10 * stripSpan) * Double(frameHeight)
        let yTipMax = (layout.slotStripBottom - 0.015 * stripSpan) * Double(frameHeight)
        let shoulderOffset = layout.slotCenterPitch * 0.70

        enum SlotKind { case none, violet, gold }
        struct SlotEval {
            let kind: SlotKind
            let total: Int
            let anyContour: Bool
        }

        func pixelAt(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let cx = max(0, min(width - 1, x))
            let cy = max(0, min(bandHeight - 1, y))
            return image[cx, cy]
        }

        func probe(_ fx: Double, _ fy: Double) -> (Bool, Bool) {
            var foundGold = false
            var foundViolet = false
            let ix = Int(fx.rounded())
            let iy = Int(fy.rounded())
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let (r, g, b) = pixelAt(ix + dx, iy + dy)
                    if Self.isGold(r, g, b) {
                        foundGold = true
                        if foundViolet { return (true, true) }
                    } else if Self.isViolet(r, g, b) {
                        foundViolet = true
                        if foundGold { return (true, true) }
                    }
                }
            }
            return (foundGold, foundViolet)
        }

        // Fast pre-check at the middle baseline before any 7-step sweep:
        // at least one of the 9 fixed slot positions must have a dark hollow
        // center AND marker ink on both lower vertical walls. Rejects bright
        // banners/maps in ~9 pixel reads and dark non-hack clutter in < 1 ms/100.
        let yTipMid = (yTipMin + yTipMax) * 0.5
        let yCornerMid = yTipMid - chevronDrop
        let yWallA = yCornerMid - sideDrop * 0.35
        let yWallB = yCornerMid
        let yCenterMid = yCornerMid - sideDrop * 0.45
        if Int((yCornerMid - sideDrop).rounded()) - radius >= 0 && Int(yTipMid.rounded()) + radius < bandHeight {
            var anyCandidate = false
            for idx in 0..<9 {
                let cx = (0.5 + Double(idx - 4) * halfPitch) * Double(width)
                let (cr, cg, cb) = pixelAt(Int(cx.rounded()), Int(yCenterMid.rounded()))
                if Int(max(cr, max(cg, cb))) > 110 { continue }
                let (laG, laV) = probe(cx - halfW, yWallA)
                let (lbG, lbV) = (laG || laV) ? (false, false) : probe(cx - halfW, yWallB)
                guard laG || laV || lbG || lbV else { continue }
                let (raG, raV) = probe(cx + halfW, yWallA)
                let (rbG, rbV) = (raG || raV) ? (false, false) : probe(cx + halfW, yWallB)
                if raG || raV || rbG || rbV {
                    anyCandidate = true
                    break
                }
            }
            guard anyCandidate else { return nil }
        }

        func evaluateSlot(cx: Double, yTip: Double, checkFlankOnly: Bool) -> SlotEval {
            let yCorner = yTip - chevronDrop
            let yMid = yCorner - sideDrop

            // Hollow interior check FIRST (9 single-pixel reads): immediately
            // eliminates solid banners, result-screen glyphs and bright maps
            // without running contour probes when not evaluating a flank.
            var maxHi = 0
            var sumLuma = 0
            for xf in [-0.32, 0.0, 0.32] {
                for yf in [0.15, 0.55, 0.90] {
                    let x = Int((cx + xf * halfW).rounded())
                    let y = Int((yMid + yf * (yCorner - yMid) + (xf == 0.0 ? 0.25 * chevronDrop : 0.0)).rounded())
                    let (r, g, b) = pixelAt(x, y)
                    maxHi = max(maxHi, Int(max(r, max(g, b))))
                    sumLuma += (77 * Int(r) + 150 * Int(g) + 29 * Int(b)) >> 8
                }
            }
            let meanLuma = sumLuma / 9
            let goldInteriorOK = meanLuma <= 65 && maxHi <= 95
            let violetInteriorOK = meanLuma <= 35 && maxHi <= 60
            if !checkFlankOnly && !goldInteriorOK {
                return SlotEval(kind: .none, total: 0, anyContour: false)
            }

            var gSideL = 0, gSideR = 0, gDiagL = 0, gDiagR = 0
            var vSideL = 0, vSideR = 0, vDiagL = 0, vDiagR = 0

            for s in 0..<6 {
                let y = yMid + (Double(s) / 5.0) * (yCorner - yMid)
                let (gl, vl) = probe(cx - halfW, y)
                if gl { gSideL += 1 }
                if vl { vSideL += 1 }
                let (gr, vr) = probe(cx + halfW, y)
                if gr { gSideR += 1 }
                if vr { vSideR += 1 }
            }
            // Early exit when neither gold nor violet has vertical-wall support.
            let goldSidesOK = goldInteriorOK && gSideL >= 5 && gSideR >= 5
            let violetSidesOK = violetInteriorOK && vSideL >= 5 && vSideR >= 5
            if !checkFlankOnly && !goldSidesOK && !violetSidesOK {
                return SlotEval(kind: .none, total: max(gSideL + gSideR, vSideL + vSideR), anyContour: false)
            }

            for s in 0..<12 {
                let t = Double(s + 1) / 12.0
                let y = yCorner + t * (yTip - yCorner)
                let xOff = halfW * (1.0 - t)
                let (gl, vl) = probe(cx - xOff, y)
                if gl { gDiagL += 1 }
                if vl { vDiagL += 1 }
                let (gr, vr) = probe(cx + xOff, y)
                if gr { gDiagR += 1 }
                if vr { vDiagR += 1 }
            }

            let gTotal = gSideL + gSideR + gDiagL + gDiagR
            let vTotal = vSideL + vSideR + vDiagL + vDiagR
            let anyContour = max(gTotal, vTotal) >= 18

            if goldSidesOK && gDiagL >= 9 && gDiagR >= 9 && gTotal >= 28 && gTotal > vTotal * 2 {
                return SlotEval(kind: .gold, total: gTotal, anyContour: anyContour)
            }
            if violetSidesOK && vDiagL >= 9 && vDiagR >= 9 && vTotal >= 28 && vTotal > gTotal * 2 {
                return SlotEval(kind: .violet, total: vTotal, anyContour: anyContour)
            }
            return SlotEval(kind: .none, total: max(gTotal, vTotal), anyContour: anyContour)
        }

        func gapIsDark(xFraction: Double, yTip: Double) -> Bool {
            let yCorner = yTip - chevronDrop
            let yMid = yCorner - sideDrop
            let ix = Int((xFraction * Double(width)).rounded())
            var dark = 0
            for s in 0..<6 {
                let y = Int((yMid + (Double(s) / 5.0) * (yCorner - yMid)).rounded())
                let (r, g, b) = pixelAt(ix, y)
                if max(r, max(g, b)) < 75 && !Self.isGold(r, g, b) && !Self.isViolet(r, g, b) {
                    dark += 1
                }
            }
            return dark >= 5
        }

        var matchedCountMask = 0
        var bestSlotCount = 0
        var bestHighlight: Int?
        var bestScore = -1
        let maxSlots = min(5, SequenceTable.maximumLength)

        for step in 0...6 {
            let yTip = yTipMin + (Double(step) / 6.0) * (yTipMax - yTipMin)
            let yMid = yTip - chevronDrop - sideDrop
            guard Int(yMid.rounded()) - radius >= 0, Int(yTip.rounded()) + radius < bandHeight else { continue }

            var evals = [SlotEval](repeating: SlotEval(kind: .none, total: 0, anyContour: false), count: 9)
            var evaluatedFull = [Bool](repeating: false, count: 9)
            for idx in 0..<9 {
                let k = idx - 4
                let cx = (0.5 + Double(k) * halfPitch) * Double(width)
                evals[idx] = evaluateSlot(cx: cx, yTip: yTip, checkFlankOnly: false)
                if evals[idx].kind != .none { evaluatedFull[idx] = true }
            }

            func flankHasContour(_ k: Int) -> Bool {
                guard k >= -4 && k <= 4 else { return false }
                let idx = k + 4
                if !evaluatedFull[idx] {
                    let cx = (0.5 + Double(k) * halfPitch) * Double(width)
                    evals[idx] = evaluateSlot(cx: cx, yTip: yTip, checkFlankOnly: true)
                    evaluatedFull[idx] = true
                }
                return evals[idx].anyContour
            }

            for n in 1...maxSlots {
                var goldIndex: Int?
                var valid = true
                var score = 0
                let firstK = -(n - 1)
                let lastK = n - 1
                for i in 0..<n {
                    let k = firstK + 2 * i
                    let eval = evals[k + 4]
                    if eval.kind == .none { valid = false; break }
                    if eval.kind == .gold {
                        if goldIndex != nil { valid = false; break }
                        goldIndex = i
                    }
                    score += eval.total
                }
                if !valid { continue }
                // Reject truncated rows if an adjacent outer slot also shows contour.
                if flankHasContour(firstK - 2) || flankHasContour(lastK + 2) { continue }
                // Reject ambiguous periodic clutter matching both odd and even parities.
                let parity = (n - 1) & 1
                var oppositeHit = false
                for k in -4...4 where (abs(k) & 1) != parity {
                    if evals[k + 4].kind != .none { oppositeHit = true; break }
                }
                if oppositeHit { continue }
                // Require dark gaps between slots (or dark shoulders around a 1-slot row).
                var gapsOK = true
                if n == 1 {
                    if !gapIsDark(xFraction: 0.5 - shoulderOffset, yTip: yTip)
                        || !gapIsDark(xFraction: 0.5 + shoulderOffset, yTip: yTip) {
                        gapsOK = false
                    }
                } else {
                    for i in 0..<(n - 1) {
                        let gapK = firstK + 2 * i + 1
                        if !gapIsDark(xFraction: 0.5 + Double(gapK) * halfPitch, yTip: yTip) {
                            gapsOK = false
                            break
                        }
                    }
                }
                if !gapsOK { continue }

                matchedCountMask |= (1 << n)
                if score > bestScore {
                    bestScore = score
                    bestSlotCount = n
                    bestHighlight = goldIndex
                }
            }
        }

        // Accept only when a unique slot count matched across vertical baselines.
        guard bestSlotCount > 0, matchedCountMask.nonzeroBitCount == 1 else { return nil }
        let firstK = -(bestSlotCount - 1)
        let centers = (0..<bestSlotCount).map { 0.5 + Double(firstK + 2 * $0) * halfPitch }
        return SlotStripReading(
            slotCount: bestSlotCount,
            highlightedIndex: bestHighlight,
            markerCentersX: centers,
            hasInputTimerBar: hasTimerBar(band),
            isPartlyCovered: true)
    }

    /// How many rows at the top of the strip something bright hangs over.
    ///
    /// An iOS notification slides down over the header and the tops of the
    /// indicators while the game carries on underneath, and a window placed
    /// just above the strip can reach its first rows with its border. Across
    /// the strip either lights almost every column of a row, while the game's
    /// own indicators leave most of a row dark, so only a run of such rows
    /// starting at the top of the strip counts.
    func litRowsFromTop(_ band: FrameTopBand, in rows: Range<Int>) -> Int {
        let image = band.image
        let required = Int((layout.bannerMinimumRowCoverage * Double(image.width)).rounded(.up))
        var count = 0
        for y in rows {
            var lit = 0
            for x in 0..<image.width {
                let (r, g, b) = image[x, y]
                if max(r, max(g, b)) >= 60 { lit += 1 }
            }
            guard lit >= required else { break }
            count += 1
        }
        return count
    }

    /// The first strip row below a banner hanging over the strip, or nil when
    /// the lit run is too short to be one.
    ///
    /// The banner's frosted glass passes a blurred, recoloured copy of the
    /// indicators, which must not be read as indicators. A dark window, such
    /// as Picture in Picture, is not a banner: its lower edge inside the strip
    /// is reported as `coveredByOverlay`.
    func firstRowBelowBanner(litRowsFromTop count: Int, band: FrameTopBand) -> Int? {
        let stripTop = band.rows(layout.slotStripTop, layout.slotStripBottom).lowerBound
        let minimumRows = max(1, Int((layout.bannerMinimumHeight * Double(band.frameHeight)).rounded(.up)))
        guard count >= minimumRows else { return nil }
        // The banner's lower edge is antialiased and shadowed.
        return stripTop + count + layout.bannerEdgeTolerance(frameHeight: band.frameHeight)
    }

    /// The complete countdown track below the indicators. Its centred progress
    /// shrinks and turns magenta near the end, while the violet rail still
    /// spans the same screen coordinates. A PiP edge alone is not a timer.
    public func hasTimerBar(_ band: FrameTopBand) -> Bool {
        let rows = band.rows(layout.inputTimerBarTop, layout.inputTimerBarBottom)
        guard !rows.isEmpty else { return false }
        let image = band.image
        let required = Int(layout.inputTimerBarMinimumWidth * Double(image.width))
        let tolerance = layout.inputTimerEndpointTolerance * Double(image.width)
        let expectedLeft = layout.inputTimerTrackLeft * Double(image.width)
        let expectedRight = layout.inputTimerTrackRight * Double(image.width)
        // A few compression/antialiasing pixels may interrupt the thin rail.
        let maximumGap = max(1, Int(Double(image.width) * 0.005))
        for y in rows {
            var start: Int?
            var last = -1
            var progressRun = 0, longestProgressRun = 0
            func matchesTrack() -> Bool {
                guard let start else { return false }
                return abs(Double(start) - expectedLeft) <= tolerance
                    && abs(Double(last) - expectedRight) <= tolerance
                    && longestProgressRun >= required
            }
            for x in 0..<image.width {
                let (r, g, b) = image[x, y]
                let magenta = r > 130 && b > 65 && Int(r) - Int(g) > 45 && Int(b) - Int(g) > 20
                let progress = Self.isGold(r, g, b) || magenta
                if progress || Self.isViolet(r, g, b) {
                    if start == nil { start = x }
                    last = x
                    progressRun = progress ? progressRun + 1 : 0
                    longestProgressRun = max(longestProgressRun, progressRun)
                } else {
                    progressRun = 0
                    if start != nil, x - last > maximumGap {
                        if matchesTrack() { return true }
                        start = nil
                        longestProgressRun = 0
                    }
                }
            }
            if matchesTrack() { return true }
        }
        return false
    }
}
