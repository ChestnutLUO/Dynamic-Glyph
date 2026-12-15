import CoreGraphics
import CoreText
import Foundation
import GlyphRecognition

/// The next hack countdown in the floating window, in each
/// `FloatingCountdownStyle`.
extension GlyphDisplayRenderer {
    // MARK: - Colours

    /// `first` weighted `amount`, `second` the rest.
    func mix(_ first: CGColor, _ second: CGColor, _ amount: CGFloat) -> CGColor {
        let a = first.components ?? [0, 0, 0, 1], b = second.components ?? [0, 0, 0, 1]
        func channel(_ index: Int) -> CGFloat {
            let x = index < a.count ? a[index] : 1, y = index < b.count ? b[index] : 1
            return x * amount + y * (1 - amount)
        }
        return CGColor(red: channel(0), green: channel(1), blue: channel(2), alpha: 1)
    }

    /// How far the edge's lighter and darker tones sit from its own colour,
    /// in each channel. The window finder takes the top edge's commonest
    /// colour for its colour, and it must stay within 48 of the bottom
    /// edge's (`FloatingWindowFinder.colourTolerance`); the bar is lighter
    /// for the time left and darker for the rest, so either can be the
    /// commonest. A capture's colour conversion can stretch the step, so it
    /// keeps a margin of a third below 48.
    static let edgeToneStep: CGFloat = 32.0 / 255

    /// `colour` with `amount` added to each channel, held to 0...1. Taken
    /// down, a channel below half its range moves in proportion to its
    /// value: a capture's colour conversion stretches the differences
    /// between small values, and the alert orange's blue, 0.16, taken down
    /// by the whole step, came out 50 from the edge's own when drawn into a
    /// device RGB frame, past the window finder's 48.
    func shifted(_ colour: CGColor, by amount: CGFloat) -> CGColor {
        let c = colour.components ?? [0, 0, 0, 1]
        func channel(_ index: Int) -> CGFloat {
            let value = index < c.count ? c[index] : 0
            let move = amount < 0 ? amount * min(1, value / 0.5) : amount
            return min(1, max(0, value + move))
        }
        return CGColor(red: channel(0), green: channel(1), blue: channel(2), alpha: 1)
    }

    /// The time left on the edge.
    func lighter(_ frame: CGColor) -> CGColor { shifted(frame, by: Self.edgeToneStep) }
    /// The time gone on the edge.
    func darker(_ frame: CGColor) -> CGColor { shifted(frame, by: -Self.edgeToneStep) }
    /// The blocks' other portals.
    func lighterHalf(_ frame: CGColor) -> CGColor { shifted(frame, by: Self.edgeToneStep / 2) }

    /// Whether `style` draws something for `countdown`: the border, the
    /// blocks and the badge while a countdown runs; the colour style also
    /// through the three seconds a portal is marked ready.
    func showsCountdown(_ countdown: WindowCountdown?, style: FloatingCountdownStyle) -> Bool {
        guard let countdown else { return false }
        return countdown.isRunning || style == .colour
    }

    /// The window's edge while `style` shows `countdown`; nil when it shows
    /// nothing, and the status edge is drawn as before.
    ///
    /// While the countdown shows, the style takes the edge in place of the
    /// status colour, in every state, during a hack too, so the hack's
    /// status never frames the countdown: violet
    /// (`Palette.countdownCalm`); orange in a portal countdown's last ten
    /// seconds for every style but the badge, whose pill turns orange
    /// instead; white while the colour style's ready flash is lit. One state
    /// keeps its colour: a warning (stopped, stale, our own window over the
    /// indicators, a changed slot count) turns the edge red as before,
    /// because it says the Glyphs shown can't be trusted, which the player
    /// must see during a hack. The tiles, the red outline of a Glyph drawn
    /// differently and the check marks are drawn inside the edge either way.
    func countdownFrame(_ snapshot: GlyphDisplaySnapshot, atUptime now: Double, countdown: WindowCountdown?,
                        style: FloatingCountdownStyle) -> CGColor? {
        guard showsCountdown(countdown, style: style), let countdown else { return nil }
        let tone = snapshot.visibleGear(atUptime: now)?.tone ?? snapshot.displayStatus(atUptime: now).tone
        if tone == .warning { return palette.warning }
        if style == .colour, countdown.flashes { return palette.primaryText }
        if countdown.isRunning, countdown.isAlert, style != .badge { return palette.countdownAlert }
        return palette.countdownCalm
    }

    // MARK: - Border and blocks

    /// The straight part of the window's top edge, between its rounded
    /// corners, which the border's bar and the blocks take in place of the
    /// edge's own colour.
    func edgeBar(_ size: CGSize, windowCornerRadius: CGFloat) -> CGRect {
        let edge = ringWidth(size)
        let corner = max(windowCornerRadius, edge)
        return CGRect(x: corner, y: 0, width: max(0, size.width - 2 * corner), height: edge)
    }

    /// The width over which the top edge passes from one tone to the next.
    /// The window finder follows the top edge only along neighbouring pixels
    /// at most 24 apart in each channel (`FloatingWindowFinder.smoothStep`);
    /// a window shown 0.45 capture pixels to a canvas unit then still steps
    /// about 11 a pixel from the lighter tone to the darker.
    func edgeRamp(_ size: CGSize) -> CGFloat { max(2, size.width * 0.02) }

    /// One stretch of the top edge in one colour, in canvas units.
    struct EdgeTone {
        let from: CGFloat
        let to: CGFloat
        let colour: CGColor
    }

    /// Fills the top edge with `tones`, each change spread over `edgeRamp`:
    /// the tones averaged over a sliding window that wide, so a stretch at
    /// least that wide keeps its own colour at its middle. Outside the
    /// tones the edge keeps `frame`.
    func drawEdgeTones(_ tones: [EdgeTone], frame: CGColor, size: CGSize, in context: CGContext) {
        let width = size.width
        guard width > 0 else { return }
        let ramp = edgeRamp(size)
        var stretches: [(from: CGFloat, to: CGFloat, rgb: [CGFloat])] = []
        func rgb(_ colour: CGColor) -> [CGFloat] {
            let c = colour.components ?? [0, 0, 0, 1]
            return (0..<3).map { $0 < c.count ? c[$0] : 0 }
        }
        var x: CGFloat = 0
        for tone in tones.sorted(by: { $0.from < $1.from }) {
            let from = max(x, tone.from), to = min(width, tone.to)
            guard to > from else { continue }
            if from > x { stretches.append((x, from, rgb(frame))) }
            stretches.append((from, to, rgb(tone.colour)))
            x = to
        }
        if x < width { stretches.append((x, width, rgb(frame))) }
        // Past either end of the canvas the edge goes on in the frame's
        // colour, as the window's sides do.
        func average(at point: CGFloat) -> [CGFloat] {
            let low = point - ramp / 2, high = point + ramp / 2
            var sum: [CGFloat] = [0, 0, 0]
            var covered: CGFloat = 0
            for stretch in stretches {
                let overlap = min(high, stretch.to) - max(low, stretch.from)
                guard overlap > 0 else { continue }
                for c in 0..<3 { sum[c] += stretch.rgb[c] * overlap }
                covered += overlap
            }
            let outside = ramp - covered
            let frameRGB = rgb(frame)
            return (0..<3).map { (sum[$0] + frameRGB[$0] * outside) / ramp }
        }
        // Between these points the average changes linearly, so a gradient
        // through them draws it exactly.
        var points: Set<CGFloat> = [0, width]
        for stretch in stretches.dropFirst() {
            points.insert(min(width, max(0, stretch.from - ramp / 2)))
            points.insert(min(width, max(0, stretch.from + ramp / 2)))
        }
        let sorted = points.sorted()
        let colours = sorted.map { point -> CGColor in
            let c = average(at: point)
            return CGColor(red: c[0], green: c[1], blue: c[2], alpha: 1)
        }
        guard let gradient = CGGradient(colorsSpace: frame.colorSpace, colors: colours as CFArray,
                                        locations: sorted.map { $0 / width }) else { return }
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: width, height: ringWidth(size)))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: 0), options: [])
        context.restoreGState()
    }

    /// The five minute scale along the top edge: lighter than the edge for
    /// the nearest portal's time left, the edge's own colour up to the
    /// furthest other portal with a darker notch where each portal between
    /// ends, darker for the rest. The drone alone fills it over its own
    /// scale (`WindowCountdown.droneScaleSeconds`).
    func drawEdgeBar(_ countdown: WindowCountdown, frame: CGColor, size: CGSize, windowCornerRadius: CGFloat,
                     in context: CGContext) {
        let bar = edgeBar(size, windowCornerRadius: windowCornerRadius)
        guard bar.width > 0 else { return }
        let ramp = edgeRamp(size)
        func x(_ fraction: CGFloat) -> CGFloat { bar.minX + min(1, max(0, fraction)) * bar.width }
        var tones: [EdgeTone] = []
        if countdown.portalSeconds.isEmpty, let drone = countdown.droneSeconds {
            let end = x(CGFloat(drone) / CGFloat(countdown.droneScaleSeconds))
            tones = [EdgeTone(from: bar.minX, to: end, colour: lighter(frame)),
                     EdgeTone(from: end, to: bar.maxX, colour: darker(frame))]
        } else {
            let marks = countdown.portalSeconds.map { x(CGFloat(CountdownScale.fraction(seconds: $0))) }
            guard let nearest = marks.first else { return }
            let furthest = marks.max() ?? nearest
            tones.append(EdgeTone(from: bar.minX, to: nearest, colour: lighter(frame)))
            tones.append(EdgeTone(from: furthest, to: bar.maxX, colour: darker(frame)))
            // Between them the edge's own colour, notched at each portal
            // between that ends clear of its neighbours' changes.
            for end in marks.dropFirst() where end - nearest >= ramp && furthest - end >= ramp {
                tones.append(EdgeTone(from: end - ramp / 2, to: end + ramp / 2, colour: darker(frame)))
            }
        }
        drawEdgeTones(tones, frame: frame, size: size, in: context)
    }

    /// The blocks along the top edge: five of a minute each for the portals,
    /// or the drone alone's parts (twelve of five minutes on its hour), a
    /// ramp's width apart.
    func edgeBlocks(_ countdown: WindowCountdown, size: CGSize, windowCornerRadius: CGFloat) -> [CGRect] {
        let bar = edgeBar(size, windowCornerRadius: windowCornerRadius)
        let count = countdown.portalSeconds.isEmpty ? countdown.droneScaleParts : 5
        let gap = edgeRamp(size)
        let width = max(0, (bar.width - gap * CGFloat(count - 1)) / CGFloat(count))
        return (0..<count).map {
            CGRect(x: bar.minX + CGFloat($0) * (width + gap), y: bar.minY, width: width, height: bar.height)
        }
    }

    /// Each block lighter than the edge for its part of the nearest portal's
    /// time left, a little lighter for the furthest other portal's, darker
    /// for the rest; the gaps between the blocks the edge's own colour.
    func drawEdgeBlocks(_ countdown: WindowCountdown, frame: CGColor, size: CGSize, windowCornerRadius: CGFloat,
                        in context: CGContext) {
        let blocks = edgeBlocks(countdown, size: size, windowCornerRadius: windowCornerRadius)
        guard let first = blocks.first, first.width > 0 else { return }
        let droneOnly = countdown.portalSeconds.isEmpty
        // The drone alone fills its own scale: five minutes a block on its
        // hour, a minute a block on five minutes.
        let blockSeconds = droneOnly ? countdown.droneScaleSeconds / countdown.droneScaleParts : 60
        let nearest = countdown.clockSeconds
        let furthest = droneOnly ? 0 : (countdown.portalSeconds.dropFirst().max() ?? 0)
        func filled(_ seconds: Int, in index: Int) -> CGFloat {
            CGFloat(min(max(seconds - index * blockSeconds, 0), blockSeconds)) / CGFloat(blockSeconds)
        }
        var tones: [EdgeTone] = []
        for (index, box) in blocks.enumerated() {
            let near = box.minX + box.width * filled(nearest, in: index)
            let far = max(near, box.minX + box.width * filled(furthest, in: index))
            tones.append(EdgeTone(from: box.minX, to: near, colour: lighter(frame)))
            tones.append(EdgeTone(from: near, to: far, colour: lighterHalf(frame)))
            tones.append(EdgeTone(from: far, to: box.maxX, colour: darker(frame)))
        }
        drawEdgeTones(tones, frame: frame, size: size, in: context)
    }

    // MARK: - Badge

    struct CountdownBadge {
        let pill: CGRect
        let fontSize: CGFloat
        let clock: String
        let clockX: CGFloat
        let baseline: CGFloat
        let plus: String?
        let plusSize: CGFloat
        let plusX: CGFloat
        let symbol: CGRect?
        let alert: Bool
        /// Between the row and the pill.
        static let rowGap: CGFloat = 4
    }

    /// The row the tiles and messages take beside `badge`: narrowed to end
    /// `CountdownBadge.rowGap` before the pill.
    func contentRow(_ size: CGSize, besides badge: CountdownBadge?) -> CGRect {
        var row = contentRow(size)
        if let badge { row.size.width = max(0, badge.pill.minX - CountdownBadge.rowGap - row.minX) }
        return row
    }

    /// The widest the badge gets, as a share of the row it narrows: on a
    /// narrow canvas the clock is made smaller rather than the tiles.
    static let badgeMaximumShare: CGFloat = 0.35

    /// A pill with the nearest portal's clock and "+N" other portals, or the
    /// drone's symbol and clock when no portal countdown runs. The clock is
    /// twice the size whose capitals fit the band under the row, shrunk only
    /// where the window cannot hold it or the pill would take more than
    /// `badgeMaximumShare` of the row.
    func badgeLayout(_ countdown: WindowCountdown, size: CGSize, windowCornerRadius: CGFloat) -> CountdownBadge {
        let edge = ringWidth(size)
        let row = contentRow(size)
        let capRatio = CTFontGetCapHeight(font(size: 100, weight: .semibold)) / 100
        // The band under the row, clear of anything a tile draws past it.
        let overhang = max(0, differsStrokeWidth(row) / 2 - Self.differsInset)
        let band = size.height - (row.maxY + overhang + 1.2)
        let bandFont = min(messageFontSize(row),
                           (band - max(0.6, band * 0.07) - max(1, band * 0.12)) / capRatio)
        let padRatio: CGFloat = 0.36
        let available = size.height - 2 * edge - 6
        let clock = WindowCountdown.clockText(countdown.clockSeconds)
        let plus = countdown.othersRunning > 0 ? "+\(countdown.othersRunning)" : nil
        let hasSymbol = countdown.portalSeconds.isEmpty && countdownSymbols[.drone] != nil
        func widths(_ fontSize: CGFloat) -> (pill: CGFloat, clock: CGFloat) {
            let cap = fontSize * capRatio
            let clockWidth = textWidth(clock, font: font(size: fontSize, weight: .semibold, steadyDigits: true))
            let plusWidth = plus.map { textWidth($0, font: font(size: fontSize * 0.72, weight: .semibold)) } ?? 0
            let pill = cap * 0.6 + (hasSymbol ? cap * 1.3 + cap * 0.4 : 0) + clockWidth
                + (plus != nil ? cap * 0.4 + plusWidth : 0) + cap * 0.6
            return (pill, clockWidth)
        }
        var fontSize = min(bandFont * 2, available / (capRatio * (1 + 2 * padRatio)))
        let widest = row.width * Self.badgeMaximumShare
        if widths(fontSize).pill > widest { fontSize *= widest / widths(fontSize).pill }
        let cap = fontSize * capRatio
        let height = cap * (1 + 2 * padRatio)
        let (width, clockWidth) = widths(fontSize)
        let symbolSide = cap * 1.3
        let padX = cap * 0.6, gap = cap * 0.4
        let inset = max(3, innerCornerRadius(size, windowCornerRadius: windowCornerRadius) - height / 2)
        let pill = CGRect(x: size.width - edge - inset - width, y: size.height - edge - inset - height,
                          width: width, height: height)
        var x = pill.minX + padX
        let symbol = hasSymbol ? CGRect(x: x, y: pill.midY - symbolSide / 2, width: symbolSide, height: symbolSide)
            : nil
        if hasSymbol { x += symbolSide + gap }
        return CountdownBadge(pill: pill, fontSize: fontSize, clock: clock, clockX: x,
                              baseline: pill.midY + cap / 2, plus: plus, plusSize: fontSize * 0.72,
                              plusX: x + clockWidth + gap, symbol: symbol, alert: countdown.isAlert)
    }

    func drawBadge(_ badge: CountdownBadge, in context: CGContext) {
        context.setFillColor(badge.alert ? palette.countdownAlert : palette.primaryText)
        context.addPath(CGPath(roundedRect: badge.pill, cornerWidth: badge.pill.height / 2,
                               cornerHeight: badge.pill.height / 2, transform: nil))
        context.fillPath()
        if let box = badge.symbol, let symbol = countdownSymbols[.drone] {
            drawImage(symbol, fittedIn: box, in: context)
        }
        // `draw(text:)` puts the baseline at the origin plus the size.
        draw(text: badge.clock, at: CGPoint(x: badge.clockX, y: badge.baseline - badge.fontSize),
             size: badge.fontSize, weight: .semibold, color: palette.background, in: context, steadyDigits: true)
        if let plus = badge.plus {
            draw(text: plus, at: CGPoint(x: badge.plusX, y: badge.baseline - badge.plusSize), size: badge.plusSize,
                 weight: .semibold, color: mix(palette.background, palette.primaryText, 0.62), in: context)
        }
    }
}
