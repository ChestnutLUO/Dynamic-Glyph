import AppIntents
import SwiftUI
import GlyphRecognition

/// The Dynamic Island and Lock Screen views, built from the content state and
/// whether the activity is stale, and nothing else. `GlyphLiveActivity`
/// places each in the system region of the same name.
///
/// Rendering only: every judgement was made by the tracker and arrives already
/// reduced in the content state. The extension never decides that a Glyph was
/// observed, and it has no access to the capture, the tables or the app's files.
///
/// The next hack countdowns (`IslandCountdown`) are drawn by the system
/// between updates: every time is a timer text and every bar a split bar of
/// system progress views (`GlyphSplitBar`). A timer text claims the width of
/// its widest value, so each gets a frame, never `.fixedSize()`: in the iOS 27
/// simulator a fixed-size timer drew nothing and blanked the rest of its
/// presentation with it, the whole Lock Screen card or the expanded centre and
/// bottom.
struct GlyphActivityViews {
    let state: GlyphActivityContentState
    let isStale: Bool

    // MARK: - Expanded regions

    /// During a hack the next Glyph beside the camera; after one, the
    /// countdown's caption.
    @ViewBuilder
    var expandedLeading: some View {
        switch state.mainContent {
        case .hack:
            if state.gear == nil {
                if state.upcoming.isEmpty { compactLeading } else { mark(index: 0, side: 30) }
            }
        case .countdown(let countdown):
            besideCamera { countdownCaption(countdown, named: $0) }
        case .longCooldown(let long, _):
            besideCamera { longCaption(long, named: $0) }
        case .waiting, .glyphsInFloatingWindow:
            Image(systemName: "hexagon")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.purple)
        }
    }

    /// During a hack the countdown, beside the camera; after one, the
    /// drone's small clock when it runs beside portals, since it is off the
    /// bar's scale.
    @ViewBuilder
    var expandedTrailing: some View {
        switch state.mainContent {
        case .hack:
            if state.gear == nil, let countdown = state.countdown, let shown = countdown.shown {
                HStack(spacing: 4) {
                    Image(systemName: shown.kind.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint(shown, alert: countdown.isAlert))
                        .accessibilityLabel(countdownLabel(shown.kind))
                    sideClock(shown, colour: shown.kind == .portal && countdown.isAlert ? Self.alertTint : .white)
                }
            }
        case .countdown(let countdown):
            if let drone = droneBeside(countdown) { droneClock(drone) }
        case .longCooldown(_, let countdown):
            // The short countdown stays readable beside the camera.
            if let countdown, let shown = countdown.shown {
                HStack(spacing: 4) {
                    Image(systemName: shown.kind.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint(shown, alert: countdown.isAlert))
                        .accessibilityLabel(countdownLabel(shown.kind))
                    sideClock(shown, colour: shown.kind == .portal && countdown.isAlert ? Self.alertTint : .white)
                }
            }
        case .waiting, .glyphsInFloatingWindow:
            EmptyView()
        }
    }

    /// After a hack nothing: the centre region is only as wide as the gap
    /// between the camera's sides, and the simulator cut the large clock
    /// there to "0:…" and dropped the bar below it.
    @ViewBuilder
    var expandedCenter: some View {
        switch state.mainContent {
        case .hack:
            if state.gear != nil {
                VStack(spacing: 6) {
                    Text(verbatim: gearMessage ?? state.statusLine)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    gearIcon.font(.title2)
                }
            } else {
                Text(verbatim: state.statusLine).font(.caption.weight(.semibold)).lineLimit(1)
            }
        case .countdown, .glyphsInFloatingWindow, .longCooldown:
            EmptyView()
        case .waiting:
            Text("Waiting for a Glyph hack").font(.headline).lineLimit(1)
        }
    }

    @ViewBuilder
    var expandedBottom: some View {
        switch state.mainContent {
        case .hack:
            if state.gear == nil {
                VStack(spacing: 4) {
                    slotRow(height: Self.islandTileHeight)
                    Text(verbatim: footnote).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            } else if let shown = state.countdown?.shown {
                // While a gear panel is read the countdown stays below it.
                countdownRow(shown, alert: state.countdown?.isAlert == true)
                    .font(.caption.weight(.semibold))
            }
        case .countdown(let countdown):
            // The large clock, or Ready, over the bar, both the Island's
            // full width. The bar is kept off the Island's bottom corners,
            // concentric with its edge.
            VStack(spacing: 2) {
                if countdown.readyUntil != nil {
                    readyMark(symbolSize: 40, textSize: 64, alignment: .center)
                } else if let shown = countdown.shown {
                    clock(shown, alert: countdown.isAlert, size: 64, weight: .bold, alignment: .center)
                }
                countdownBar(countdown, greys: Self.islandBandGreys).padding(.horizontal, 12)
            }
        case .longCooldown(let long, _):
            longBody(long, alignment: .center).padding(.horizontal, 8)
        case .waiting:
            EmptyView()
        case .glyphsInFloatingWindow:
            // The full width below the camera: the centre is too narrow for
            // the Japanese line, and here it wraps, if it must, instead of
            // being cut short.
            Self.floatingWindowLine(Text("Glyphs shown in floating window"))
        }
    }

    // MARK: - Compact and minimal

    /// The Glyph to draw keeps the whole region; before there is one, the
    /// progress ring says what collection has reached. One fixed box for all
    /// of them: the ring is 24 and the mark 26, and the Island resized,
    /// visibly shaking, every time a Glyph change switched between the two.
    /// The order matters: `updateAnimation` must reach the Group itself,
    /// which hands its identity transition to whichever branch is inserted
    /// or removed. Put after `.frame`, it lands on the frame instead, and a
    /// swap between badge, mark and gear icon gets the system's default
    /// transition again.
    var compactLeading: some View {
        Group {
            if state.compactShowsCountdown, let countdown = state.countdown {
                if countdown.readyUntil != nil {
                    Image(systemName: CountdownKind.portal.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Self.readyTint)
                        .accessibilityLabel(countdownLabel(.portal))
                } else if let shown = countdown.shown {
                    Image(systemName: shown.kind.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tint(shown, alert: countdown.isAlert))
                        .accessibilityLabel(countdownLabel(shown.kind))
                }
            } else if let long = state.compactLongCooldown {
                longMark(long, size: 15)
            } else if state.gear != nil {
                gearIcon
            } else if state.upcoming.isEmpty {
                badge(side: 24)
            } else {
                mark(index: 0, side: 26)
            }
        }
        .updateAnimation(state)
        .frame(width: Self.compactLeadingSide, height: Self.compactLeadingSide)
        // Beside a short countdown, a long cooldown's question or answer is
        // a small mark on the symbol's corner: inside the region's box, so
        // the countdown's digits neither move nor shrink.
        .overlay(alignment: .topTrailing) {
            if state.compactShowsCountdown, let long = state.compactLongCooldown {
                longBadge(long)
            }
        }
    }

    /// The second Glyph when there is one, otherwise the slot counter. On the
    /// last slot nothing follows, so the counter is the honest thing to show.
    /// After a hack, the countdown's time, or "Ready".
    var compactTrailing: some View {
        Group {
            if state.compactShowsCountdown, let countdown = state.countdown {
                if countdown.readyUntil != nil {
                    readyText
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Self.readyTint)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: Self.compactTimerWidth, height: Self.compactTrailingSize.height,
                               alignment: .trailing)
                } else if let shown = countdown.shown {
                    // The system counts it down; its own box, wider than the
                    // counter's, only while the countdown shows.
                    countdownTimer(shown)
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(tint(shown, alert: countdown.isAlert))
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: Self.compactTimerWidth, height: Self.compactTrailingSize.height,
                               alignment: .trailing)
                }
            } else if let long = state.compactLongCooldown {
                longCompactText(long)
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(longTint(long))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: Self.compactTimerWidth, height: Self.compactTrailingSize.height,
                           alignment: .trailing)
            } else if let gear = state.gear {
                // Items counted so far stay true once watching has lapsed.
                Text(verbatim: isStale && gear.state != .watching ? "–" : gear.compactValue)
                    .font(.caption2.monospacedDigit()).foregroundStyle(statusColour)
                    .accessibilityLabel(gearMessage ?? "")
            } else if state.glyphsInFloatingWindow {
                // No count while the Glyphs are in the floating window; the
                // counter's box, so the Island keeps its size.
                Color.clear
                    .frame(width: Self.compactTrailingSize.width, height: Self.compactTrailingSize.height)
            } else if state.upcoming.count > 1, !isStale {
                mark(index: 1, side: 20)
                    .frame(width: Self.compactTrailingSize.width, height: Self.compactTrailingSize.height)
            } else {
                // The same box as the mark, so swapping one for the other
                // does not resize the Island.
                Text(progress).font(.caption2.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(statusColour)
                    .frame(width: Self.compactTrailingSize.width, height: Self.compactTrailingSize.height)
            }
        }
        // Each branch carries its own box, so nothing sits between this and
        // the Group and the transition reaches every branch.
        .updateAnimation(state)
    }

    /// Shown when another activity takes the Island. A phone recording while
    /// capturing showed the compact form, with the screen-recording chip as a
    /// separate bubble. See IslandProgress. As in compactTrailing: transition
    /// first, so it reaches the branches, each in its own box.
    var minimal: some View {
        Group {
            if state.compactShowsCountdown, let countdown = state.countdown {
                if countdown.readyUntil != nil {
                    Image(systemName: CountdownKind.portal.symbolName)
                        .foregroundStyle(Self.readyTint)
                        .accessibilityLabel(countdownLabel(.portal))
                        .frame(width: Self.minimalSide, height: Self.minimalSide)
                } else if let shown = countdown.shown {
                    countdownTimer(shown)
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(tint(shown, alert: countdown.isAlert))
                        .multilineTextAlignment(.center)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: Self.minimalTimerWidth, height: Self.minimalSide)
                }
            } else if let long = state.compactLongCooldown {
                longMark(long, size: 13).frame(width: Self.minimalSide, height: Self.minimalSide)
            } else if state.gear != nil {
                gearIcon.frame(width: Self.minimalSide, height: Self.minimalSide)
            } else {
                badge(side: 24).frame(width: Self.minimalSide, height: Self.minimalSide)
            }
        }
        .updateAnimation(state)
    }

    /// The Island's own edge carries the status, as the Picture in Picture
    /// window's edge does: seen at a glance in every presentation, and
    /// needing no room the Glyphs could use.
    var keylineColour: Color { statusColour }

    // MARK: - Lock Screen

    /// The Island's hierarchy, left aligned, with lighter greys for the
    /// bands: the card turns mid grey over a pale wallpaper, which hides the
    /// darker steps in the track.
    @ViewBuilder
    var lockScreen: some View {
        switch state.mainContent {
        case .hack:
            hackLockScreen
        case .countdown(let countdown):
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    countdownCaption(countdown)
                    Spacer(minLength: 8)
                    if let drone = droneBeside(countdown) { droneClock(drone) }
                }
                .frame(minHeight: Self.lockCaptionHeight)
                if countdown.readyUntil != nil {
                    readyMark(symbolSize: 32, textSize: 52, alignment: .leading)
                } else if let shown = countdown.shown {
                    clock(shown, alert: countdown.isAlert, size: 52, weight: .bold, alignment: .leading)
                }
                countdownBar(countdown, greys: Self.lockBandGreys)
            }
        case .longCooldown(let long, let countdown):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    longCaption(long)
                    if let countdown, let shown = countdown.shown {
                        Spacer(minLength: 8)
                        countdownRow(shown, alert: countdown.isAlert)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .frame(minHeight: Self.lockCaptionHeight)
                longBody(long, alignment: .leading)
            }
        case .waiting:
            HStack(spacing: 6) {
                Image(systemName: "hexagon")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.purple)
                Text("Waiting for a Glyph hack").font(.headline).lineLimit(1)
                Spacer(minLength: 0)
            }
        case .glyphsInFloatingWindow:
            Self.floatingWindowLine(Text("Glyphs shown in floating window"))
        }
    }

    /// The line the expanded Island shows during a hack whose Glyphs are in
    /// the floating window: centred, on up to two lines, never cut short.
    static let floatingWindowLineFont = Font.headline

    static func floatingWindowLine(_ text: Text) -> some View {
        text.font(floatingWindowLineFont)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// During a hack the countdown shares the header line, so the Lock
    /// Screen presentation keeps its height.
    private var hackLockScreen: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: gearMessage ?? state.statusLine).font(.headline).lineLimit(1)
                if let shown = state.countdown?.shown {
                    Spacer(minLength: 8)
                    countdownRow(shown, alert: state.countdown?.isAlert == true)
                        .font(.subheadline.weight(.semibold))
                }
            }
            if state.gear != nil {
                gearIcon
            } else {
                slotRow(height: 64)
                Text(verbatim: footnote).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Sizes and colours

    /// Fixed sizes for the compact and minimal regions. The Island sizes
    /// itself to its content, so anything that changes size between updates
    /// moves the whole Island.
    static let compactLeadingSide: CGFloat = 26
    static let compactTrailingSize = CGSize(width: 26, height: 20)
    /// Room for "16:39", the longest portal cooldown the game states, and
    /// the drone's "59:59", at the compact clock's 15 points.
    static let compactTimerWidth: CGFloat = 44
    static let minimalSide: CGFloat = 24
    static let minimalTimerWidth: CGFloat = 34
    /// The room for a caption left of the camera in the expanded Island.
    /// On the iPhone 17 Pro simulator a caption starts 30 points from the
    /// screen's edge and the camera's housing 138; on a 393-point phone the
    /// housing starts 4 points sooner.
    static let captionWidthBesideCamera: CGFloat = 100
    /// The small clocks beside the camera, at 15 points.
    static let sideClockWidth: CGFloat = 48
    /// The row's timer at its largest font, the Lock Screen's subheadline.
    static let rowTimerWidth: CGFloat = 52
    /// The tiles below the camera during a hack: the caption, tiles and
    /// footnote fit the expanded Island's 160 points with them at this
    /// height.
    static let islandTileHeight: CGFloat = 46
    static let lockCaptionHeight: CGFloat = 24

    /// `GlyphDisplayRenderer.Palette.secondaryText`, the floating window's
    /// colour for the same symbol: no status colour, as the countdown is
    /// not the hack's status. The drone's colour throughout.
    static let countdownTint = Color(red: 0.62, green: 0.63, blue: 0.72)
    /// `GlyphDisplayRenderer.Palette.primaryText`, the nearest portal's.
    static let countdownBarTint = Color(red: 0.95, green: 0.95, blue: 1.00)
    /// `GlyphDisplayRenderer.Palette.countdownAlert`, the nearest portal's
    /// last ten seconds.
    static let alertTint = Color(red: 1.00, green: 0.56, blue: 0.16)
    /// "Ready": the collecting status colour.
    static let readyTint = Color(red: 0.45, green: 0.85, blue: 0.95)
    /// The bands after the nearest step down in grey, so each band's end can
    /// be told from its neighbour's. Over the Island's black the steps can go
    /// dark; the Lock Screen's stay lighter.
    static let islandBandGreys: [Color] = [Color(white: 0.62), Color(white: 0.47), Color(white: 0.36)]
    static let lockBandGreys: [Color] = [Color(white: 0.80), Color(white: 0.66), Color(white: 0.54)]
    /// The drone alone: an hour, cut in twelve five-minute parts.
    static let droneScale: TimeInterval = 3600
    static let droneSegments = 12

    // MARK: - Next hack countdown

    /// "Next hack" or "Drone" after the symbol of what the large clock
    /// counts; during Ready, the portal symbol in the Ready colour.
    private func countdownCaption(_ countdown: IslandCountdown, named: Bool = true) -> some View {
        let ready = countdown.readyUntil != nil
        let kind: CountdownKind = ready ? .portal : countdown.shown?.kind ?? .portal
        let colour = ready ? Self.readyTint
            : countdown.shown.map { tint($0, alert: countdown.isAlert) } ?? Self.countdownBarTint
        let name = kind == .portal
            ? Text("Next hack", comment: "Live Activity caption above the time until a portal can be hacked again.")
            : Text("Drone", comment: "Live Activity caption above the time until the drone can move again, when no portal cooldown runs.")
        return captionRow(symbol: kind.symbolName, colour: colour, name: name, named: named)
    }

    /// A caption's symbol and name on one line, at their own width: the
    /// leading region would otherwise cut the name short. Without the name,
    /// the symbol alone, which VoiceOver then reads as the name.
    private func captionRow(symbol: String, colour: Color, name: Text, named: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colour)
                .accessibilityHidden(named)
                .accessibilityLabel(name)
            if named {
                name.font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize()
    }

    /// The expanded Island's caption beside the camera. The system draws
    /// nothing under the camera, so a caption wider than the room beside it
    /// lost its end there: "Portal burnout" in Chinese and Japanese, and any
    /// caption at a large text size. Such a caption is drawn as its symbol
    /// alone; the clock or the question below says what it is.
    private func besideCamera(@ViewBuilder _ caption: (_ named: Bool) -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            caption(true)
            caption(false)
        }
        .frame(width: Self.captionWidthBesideCamera, alignment: .leading)
    }

    /// The drone runs beside portals, or beside a Ready: off the bar's
    /// scale, it gets the small clock instead.
    private func droneBeside(_ countdown: IslandCountdown) -> CountdownShown? {
        guard !countdown.portalEnds.isEmpty || countdown.readyUntil != nil, let end = countdown.droneEnd else {
            return nil
        }
        return CountdownShown(kind: .drone, end: end, othersRunning: 0)
    }

    /// Drawn and counted down by the system, so it needs no update until
    /// the countdown ends. The range starts no later than its end, which a
    /// countdown that ended before this view was drawn would otherwise break.
    private func countdownTimer(_ countdown: CountdownShown) -> Text {
        Text(timerInterval: min(Date.now, countdown.end)...countdown.end, countsDown: true)
    }

    /// White for a portal, orange in its last ten seconds; the window's
    /// secondary grey for the drone, which never alerts.
    private func tint(_ countdown: CountdownShown, alert: Bool) -> Color {
        if countdown.kind == .drone { return Self.countdownTint }
        return alert ? Self.alertTint : Self.countdownBarTint
    }

    /// The large clock, filling the width offered.
    private func clock(_ countdown: CountdownShown, alert: Bool, size: CGFloat, weight: Font.Weight,
                       alignment: HorizontalAlignment) -> some View {
        countdownTimer(countdown)
            .font(.system(size: size, weight: weight).monospacedDigit())
            .foregroundStyle(countdown.kind == .portal && alert ? Self.alertTint : .white)
            .lineLimit(1)
            .multilineTextAlignment(textAlignment(alignment))
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            .accessibilityLabel(countdownLabel(countdown.kind))
    }

    /// A small clock beside the camera, in its own box at the trailing
    /// end. No line limit and no text alignment: with them the simulator cut
    /// the last digit of "0:07" and "24:47" at the box's edge.
    private func sideClock(_ countdown: CountdownShown, colour: Color) -> some View {
        countdownTimer(countdown)
            .font(.system(size: 15, weight: .semibold).monospacedDigit())
            .foregroundStyle(colour)
            .frame(width: Self.sideClockWidth, alignment: .trailing)
            .accessibilityLabel(countdownLabel(countdown.kind))
    }

    private func textAlignment(_ alignment: HorizontalAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .trailing: return .trailing
        default: return .center
        }
    }

    private func droneClock(_ drone: CountdownShown) -> some View {
        HStack(spacing: 4) {
            Image(systemName: CountdownKind.drone.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            sideClock(drone, colour: Self.countdownTint)
        }
        .foregroundStyle(Self.countdownTint)
    }

    /// The symbol, the time left and "+N" when other portals run: below a
    /// gear panel being read, and on the Lock Screen's header during a hack.
    private func countdownRow(_ countdown: CountdownShown, alert: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: countdown.kind.symbolName)
                .foregroundStyle(tint(countdown, alert: alert))
                .accessibilityLabel(countdownLabel(countdown.kind))
            countdownTimer(countdown).monospacedDigit().lineLimit(1)
                .foregroundStyle(countdown.kind == .portal && alert ? Self.alertTint : .primary)
                .frame(width: Self.rowTimerWidth, alignment: .leading)
            if countdown.othersRunning > 0 {
                moreRunning(countdown.othersRunning)
            }
        }
    }

    private func moreRunning(_ count: Int) -> some View {
        Text(verbatim: "+\(count)")
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityLabel(String(localized: "\(count) more running",
                                       comment: "VoiceOver label in the Live Activity: how many other cooldowns run beside the one shown."))
    }

    /// Portals: a band each for the nearest four, "+N" after the bar for the
    /// rest. The drone alone: its own hour, cut in twelve five-minute parts,
    /// or five minutes while long cooldowns are hidden. A Ready with no
    /// portal left: the empty track.
    @ViewBuilder
    private func countdownBar(_ countdown: IslandCountdown, greys: [Color]) -> some View {
        if !countdown.portalEnds.isEmpty {
            HStack(spacing: 8) {
                GlyphSplitBar(bands: bands(countdown, greys: greys))
                if countdown.portalsBeyond > 0 {
                    moreRunning(countdown.portalsBeyond)
                        .font(.system(size: 15, weight: .semibold))
                        .fixedSize()
                }
            }
        } else if countdown.readyUntil == nil, let drone = countdown.droneEnd {
            if countdown.droneOnHourScale {
                GlyphSplitBar(bands: [GlyphSplitBar.Band(end: drone, colour: Self.countdownTint)],
                              scale: Self.droneScale, segments: Self.droneSegments)
            } else {
                // Shown only once under five minutes are left: the portals' scale.
                GlyphSplitBar(bands: [GlyphSplitBar.Band(end: drone, colour: Self.countdownTint)])
            }
        } else {
            GlyphSplitBar(bands: [])
        }
    }

    /// The nearest band in the clock's colour, white during a Ready, which
    /// has no clock; the others in steps of grey.
    private func bands(_ countdown: IslandCountdown, greys: [Color]) -> [GlyphSplitBar.Band] {
        countdown.portalEnds.enumerated().map { index, end in
            let colour: Color
            if index == 0 {
                colour = countdown.isAlert ? Self.alertTint : Self.countdownBarTint
            } else {
                colour = greys[min(index - 1, greys.count - 1)]
            }
            return GlyphSplitBar.Band(end: end, colour: colour)
        }
    }

    private var readyText: Text {
        Text("Ready", comment: "Live Activity: a portal's cooldown has just ended and it can be hacked again. Shown for three seconds.")
    }

    private func readyMark(symbolSize: CGFloat, textSize: CGFloat, alignment: HorizontalAlignment) -> some View {
        HStack(spacing: 10) {
            Image(systemName: CountdownKind.portal.symbolName)
                .font(.system(size: symbolSize, weight: .semibold))
                .accessibilityHidden(true)
            readyText.font(.system(size: textSize, weight: .bold))
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(Self.readyTint)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    private func countdownLabel(_ kind: CountdownKind) -> String {
        switch kind {
        case .portal:
            return String(localized: "Portal cooldown",
                          comment: "VoiceOver label in the Live Activity: the time shown is until a portal can be hacked again.")
        case .drone:
            return String(localized: "Drone cooldown",
                          comment: "VoiceOver label in the Live Activity: the time shown is until the drone can move again.")
        case .burnout:
            return String(localized: "Portal burnout",
                          comment: "Live Activity: a burned-out portal, which the game resets after a few hours. Caption of its reminder question, and its VoiceOver label.")
        }
    }

    // MARK: - Long cooldown reminder

    /// "Reminder set": the method's symbol in this colour.
    static let reminderSetTint = Color(red: 0.40, green: 0.85, blue: 0.50)

    private func longTint(_ long: LongCooldownDisplay) -> Color {
        switch long.phase {
        case .set, .done: return Self.reminderSetTint
        case .asking, .notSet: return Self.alertTint
        }
    }

    private func longSymbol(_ long: LongCooldownDisplay) -> String {
        switch long.phase {
        case .asking: return "bell.fill"
        case .set: return long.method?.symbolName ?? "checkmark"
        case .notSet: return "bell.slash.fill"
        case .done: return "checkmark.circle.fill"
        }
    }

    /// The compact and minimal Island's mark without a short countdown: the
    /// orange bell, the method's symbol once set, the slashed bell if not.
    private func longMark(_ long: LongCooldownDisplay, size: CGFloat) -> some View {
        Image(systemName: longSymbol(long))
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(longTint(long))
            .accessibilityLabel(longSummary(long))
    }

    /// The small mark on a short countdown's symbol.
    private func longBadge(_ long: LongCooldownDisplay) -> some View {
        Image(systemName: long.phase == .set ? "checkmark.circle.fill" : longSymbol(long))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(longTint(long))
            .background(Circle().fill(.black).padding(-1))
            .offset(x: 3, y: -1)
            .accessibilityLabel(longSummary(long))
    }

    /// The compact Island's text: "Remind?", "✓ 14:32" or "Not set". The
    /// time leaves out AM and PM, for the region's width.
    private func longCompactText(_ long: LongCooldownDisplay) -> Text {
        switch long.phase {
        case .asking:
            return Text("Remind?", comment: "Compact Dynamic Island, a few characters: asks whether to set a reminder for a long cooldown. Shown beside an orange bell.")
        case .set:
            let time = long.firstEnd.formatted(Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute())
            return Text(verbatim: "✓\(time)")
        case .notSet:
            return Text("Not set", comment: "Compact Dynamic Island, a few characters: a long cooldown's reminder could not be set.")
        case .done:
            return Text("Ready", comment: "Live Activity: a portal's cooldown has just ended and it can be hacked again. Shown for three seconds.")
        }
    }

    /// The symbol of what cools down and its name, over the question.
    private func longCaption(_ long: LongCooldownDisplay, named: Bool = true) -> some View {
        captionRow(symbol: long.kind.symbolName,
                   colour: long.kind == .burnout ? LongCooldownDisplay.burnoutTint : Self.countdownTint,
                   name: longKindName(long), named: named)
    }

    private func longKindName(_ long: LongCooldownDisplay) -> Text {
        switch long.kind {
        case .drone:
            return Text("Drone", comment: "Live Activity caption above the time until the drone can move again, when no portal cooldown runs.")
        case .portal:
            return Text("Portal cooldown", comment: "VoiceOver label in the Live Activity: the time shown is until a portal can be hacked again.")
        case .burnout:
            return Text("Portal burnout", comment: "Live Activity: a burned-out portal, which the game resets after a few hours. Caption of its reminder question, and its VoiceOver label.")
        }
    }

    /// The question and its buttons, or the answer, below the caption.
    @ViewBuilder
    private func longBody(_ long: LongCooldownDisplay, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            // The question carries a timer text: never fixed in size (see
            // the type's note), two lines at most.
            longHeadline(long)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(textAlignment(alignment))
                .lineLimit(2)
            switch long.phase {
            case .asking:
                HStack(spacing: 10) {
                    Button(intent: AnswerLongCooldownIntent(clusterID: long.clusterID, remind: true)) {
                        Label {
                            Text("Remind me", comment: "Button on a long cooldown's question in the Dynamic Island and on the Lock Screen: set a reminder for when the cooldown ends.")
                        } icon: {
                            Image(systemName: "bell.fill")
                        }
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(long.kind == .burnout ? LongCooldownDisplay.burnoutTint : Self.alertTint)
                    Button(intent: AnswerLongCooldownIntent(clusterID: long.clusterID, remind: false)) {
                        Text("No", comment: "Button on a long cooldown's question in the Dynamic Island and on the Lock Screen: no reminder.")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            case .set:
                Label {
                    longMethodName(long)
                } icon: {
                    Image(systemName: longSymbol(long)).foregroundStyle(Self.reminderSetTint)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            case .notSet:
                longReason(long)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(textAlignment(alignment))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            case .done:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    /// The question's line with the time left, or the answer's.
    private func longHeadline(_ long: LongCooldownDisplay) -> Text {
        switch long.phase {
        case .asking:
            let left = Text(timerInterval: min(Date.now, long.firstEnd)...long.firstEnd, countsDown: true)
            switch long.kind {
            case .burnout where long.count > 1:
                return Text("\(long.count) portals reset from \(long.firstEnd, format: .dateTime.hour().minute()) to \(long.lastEnd, format: .dateTime.hour().minute()). Remind me?",
                            comment: "Question in the Dynamic Island and on the Lock Screen for several burned-out portals that reset within five minutes and share one reminder. First: how many. Second and third: when the first and the last reset.")
            case .burnout:
                return Text("Portal resets in \(left). Remind me?",
                            comment: "Question in the Dynamic Island and on the Lock Screen when a burned-out portal was read. The placeholder is the time until the game resets it, counting down, such as 3:29:05.")
            case _ where long.count > 1:
                return Text("\(long.count) cooldowns end from \(long.firstEnd, format: .dateTime.hour().minute()) to \(long.lastEnd, format: .dateTime.hour().minute()). Remind me?",
                            comment: "Long cooldown question for several cooldowns that share one reminder. First: how many. Second and third: when the first and the last end.")
            case .drone:
                return Text("Drone can move in \(left). Remind me?",
                            comment: "Long cooldown question in the Dynamic Island and on the Lock Screen. The placeholder is the time left, counting down, such as 52:10.")
            case .portal:
                return Text("Cooldown ends in \(left). Remind me?",
                            comment: "Long cooldown question in the Dynamic Island and on the Lock Screen, for a cooldown with no name of its own. The placeholder is the time left, counting down.")
            }
        case .set:
            return Text("Reminder set for \(long.firstEnd, format: .dateTime.hour().minute())",
                        comment: "Dynamic Island and Lock Screen, for four seconds after a long cooldown's reminder was scheduled. The placeholder is the time it goes off.")
        case .notSet:
            return Text("Reminder not set", comment: "Dynamic Island and Lock Screen, for four seconds when a long cooldown's reminder could not be scheduled.")
        case .done:
            switch long.kind {
            case .burnout where long.count > 1:
                return Text("\(long.count) portals can be hacked again",
                            comment: "Reminder for several burned-out portals that the game has reset, on the Dynamic Island and Lock Screen while capture runs, and as the alarm's or notification's title. The placeholder is how many.")
            case .burnout:
                return Text("The portal can be hacked again",
                            comment: "Reminder when a burned-out portal has been reset by the game, on the Dynamic Island and Lock Screen while capture runs, and as the alarm's or notification's title.")
            case _ where long.count > 1:
                return Text("\(long.count) cooldowns have ended",
                            comment: "Dynamic Island and Lock Screen, for four seconds when the reminder for several long cooldowns goes off while capture runs. The placeholder is how many.")
            case .drone:
                return Text("Your drone can move again",
                            comment: "Dynamic Island and Lock Screen, for four seconds when the drone's reminder goes off while capture runs.")
            case .portal:
                return Text("Your cooldown has ended",
                            comment: "Dynamic Island and Lock Screen, for four seconds when a long cooldown's reminder goes off while capture runs.")
            }
        }
    }

    private func longMethodName(_ long: LongCooldownDisplay) -> Text {
        switch long.method {
        case .alarm:
            return Text("Alarm", comment: "How a long cooldown's reminder goes off: an alarm, as the Clock app's.")
        case .notification, nil:
            return Text("Notification", comment: "How a long cooldown's reminder goes off: a notification.")
        }
    }

    private func longReason(_ long: LongCooldownDisplay) -> Text {
        switch long.reason {
        case .notAllowed:
            return Text("Allow notifications or alarms for Dynamic Glyph in the Settings app.",
                        comment: "Why a long cooldown's reminder was not set: the iPhone does not allow the app to notify or set alarms.")
        case .failed, nil:
            return Text("iOS could not schedule it. Try again from Settings in Dynamic Glyph.",
                        comment: "Why a long cooldown's reminder was not set: the system refused it.")
        }
    }

    /// For VoiceOver, on the compact and minimal marks.
    private func longSummary(_ long: LongCooldownDisplay) -> String {
        switch long.phase {
        case .asking:
            return String(localized: "Cooldown reminder question",
                          comment: "VoiceOver label of the orange bell on the Dynamic Island: a long cooldown's question is waiting for an answer.")
        case .set:
            return String(localized: "Reminder set",
                          comment: "VoiceOver label on the Dynamic Island: a long cooldown's reminder was scheduled.")
        case .notSet:
            return String(localized: "Reminder not set",
                          comment: "Dynamic Island and Lock Screen, for four seconds when a long cooldown's reminder could not be scheduled.")
        case .done:
            return String(localized: "Cooldown ended",
                          comment: "VoiceOver label on the Dynamic Island: a long cooldown with a reminder has just ended.")
        }
    }

    // MARK: - Hack and gear

    private var gearMessage: String? {
        guard let gear = state.gear else { return nil }
        guard isStale else { return gear.message(currentHackID: state.hackID) }
        if gear.state == .watching, let items = gear.itemCount, items > 0 {
            return String(localized: "Gear status paused · \(items) items so far",
                          comment: "Live Activity, gear-only capture: the screen feed stopped; the count is what was read before.")
        }
        return String(localized: "Gear status paused", comment: "Live Activity: the screen feed is no longer refreshing the gear status.")
    }

    private var gearIcon: some View {
        Image(systemName: isStale ? "pause.circle" : state.gear?.symbol ?? "shippingbox")
            .foregroundStyle(statusColour)
            .accessibilityLabel(gearMessage ?? "")
    }

    /// The Picture in Picture edge colour for the same status, the values of
    /// `GlyphDisplayRenderer.Palette`, which the extension does not link. An activity
    /// past its stale date is old news whatever it was last told, which the
    /// window shows in its warning colour too.
    private var statusColour: Color {
        let tone = isStale ? .warning : StatusTone(rawValue: state.statusTone) ?? .idle
        switch tone {
        case .warning: return Color(red: 1.00, green: 0.42, blue: 0.42)
        case .tentative: return Color(red: 1.00, green: 0.78, blue: 0.30)
        case .idle: return Color(red: 0.42, green: 0.44, blue: 0.52)
        case .collecting: return Color(red: 0.45, green: 0.85, blue: 0.95)
        // The chosen theme's Glyph accent; the default's is this
        // lavender. Every other status keeps its colour.
        case .drawing: return AppTheme.mirrored.glyphAccent
        case .done: return Color(red: 0.95, green: 0.95, blue: 1.00)
        }
    }

    /// The Glyph at `index` of the guidance window, or the plain status icon
    /// when there is no guidance. Stale content greys and keeps its dash
    /// pattern, so line style still separates observed from predicted rather
    /// than colour having to carry it alone.
    @ViewBuilder
    private func mark(index: Int, side: CGFloat) -> some View {
        if index < state.upcoming.count {
            let slot = state.upcoming[index]
            let colour: Color = isStale ? .secondary : tint(slot.provenance)
            ZStack {
                if let path = slot.path {
                    GlyphDiagramShape(path: path, layout: GlyphDiagramLayout(inset: 0.06))
                        .stroke(colour, style: StrokeStyle(lineWidth: side * 0.07, lineCap: .round,
                                                           lineJoin: .round,
                                                           dash: dashed(slot.provenance)
                                                               ? [side * 0.1, side * 0.08] : []))
                } else {
                    Text(verbatim: "?").font(.system(size: side * 0.62, weight: .semibold))
                        .foregroundStyle(colour)
                }
            }
            .frame(width: side, height: side)
            .opacity(isStale ? 0.45 : 1)
            .accessibilityLabel(label(slot, index: index))
            .accessibilityValue(qualifier(slot))
        } else {
            Image(systemName: state.isProvisional ? "eye" : "hexagon")
                .foregroundStyle(state.isProvisional ? .orange : .purple)
        }
    }

    /// The progress ring with the next Glyph, the Glyph on screen, or a status
    /// icon inside it. Before the game has shown a slot count there is no
    /// ring, and the centre gets the whole region.
    private func badge(side: CGFloat) -> some View {
        let progress = IslandProgress(state)
        let inner = progress.marks.isEmpty ? side : side * 0.64
        return ZStack {
            if !progress.marks.isEmpty {
                ring(progress, side: side)
                    .opacity(isStale ? 0.45 : 1)
            }
            centre(progress: progress, side: inner)
        }
        .frame(width: side, height: side)
        .accessibilityElement(children: .combine)
        .accessibilityValue(progressDescription(progress))
    }

    /// One segment per slot, clockwise from the top like the game's row from
    /// the left. The emphasised segment is drawn thicker, so position does not
    /// depend on colour alone.
    private func ring(_ progress: IslandProgress, side: CGFloat) -> some View {
        let count = progress.marks.count
        let gap = count > 1 ? 0.04 : 0
        let thick = side * 0.14, thin = side * 0.08
        return ZStack {
            ForEach(Array(progress.marks.enumerated()), id: \.offset) { index, mark in
                Circle()
                    .trim(from: Double(index) / Double(count) + gap / 2,
                          to: Double(index + 1) / Double(count) - gap / 2)
                    .stroke(colour(mark), lineWidth: index == progress.current ? thick : thin)
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(thick / 2)
    }

    @ViewBuilder
    private func centre(progress: IslandProgress, side: CGFloat) -> some View {
        switch progress.centre {
        case .next:
            mark(index: 0, side: side)
        case .slot(let index):
            let slot = state.slots[index]
            if let path = slot.path {
                GlyphDiagramShape(path: path, layout: GlyphDiagramLayout(inset: 0.06))
                    .stroke(isStale ? .secondary : tint(slot.provenance),
                            style: StrokeStyle(lineWidth: max(1, side * 0.08), lineCap: .round, lineJoin: .round))
                    .frame(width: side, height: side)
                    .opacity(isStale ? 0.45 : 1)
            }
        case .covered:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: side * 0.62))
                .foregroundStyle(.yellow)
                .accessibilityLabel(String(localized: "The slot row is covered",
                                           comment: "VoiceOver label in the Dynamic Island: a window or banner hides the game's slot row."))
        case .waiting(let provisional):
            Image(systemName: provisional ? "eye" : "hexagon")
                .foregroundStyle(provisional ? .orange : .purple)
        }
    }

    private func colour(_ mark: IslandProgress.Mark) -> Color {
        switch mark {
        case .held: return tint(.observed)
        case .seeing: return tint(.observing)
        case .lost: return tint(.uncertain)
        case .predicted: return tint(.predicted).opacity(0.7)
        case .ahead: return Color.secondary.opacity(0.35)
        }
    }

    /// Spoken after whatever the centre says. Empty until there is a ring.
    private func progressDescription(_ progress: IslandProgress) -> String {
        guard !progress.marks.isEmpty else { return "" }
        let held = progress.marks.filter { $0 == .held }.count
        return String(localized: "Collected: \(held) of \(progress.marks.count)",
                      comment: "VoiceOver value for the Dynamic Island progress ring. First placeholder: Glyphs collected; second: slots in the hack.")
    }

    /// The compact regions have no room for words, so the words go here.
    /// Glyph names are the game's own and stay untranslated.
    private func label(_ slot: GlyphActivityContentState.Slot, index: Int) -> String {
        let name = slot.name ?? String(localized: "an unknown Glyph",
                                       comment: "Spoken in place of a Glyph name that could not be read.")
        return index == 0
            ? String(localized: "Next to draw: \(name)",
                     comment: "VoiceOver label in the Dynamic Island. The placeholder is a Glyph name.")
            : String(localized: "Then: \(name)",
                     comment: "VoiceOver label in the Dynamic Island for the Glyph after the next one.")
    }

    /// Spoken after the label as its own phrase, so no translation has to be
    /// glued together from fragments.
    private func qualifier(_ slot: GlyphActivityContentState.Slot) -> String {
        switch (slot.provenance == .predicted, isStale) {
        case (true, true):
            return String(localized: "Predicted, may be out of date",
                          comment: "VoiceOver value: the Glyph comes from the sequence list and the display is old.")
        case (true, false):
            return String(localized: "Predicted", comment: "VoiceOver value: the Glyph comes from the sequence list.")
        case (false, true):
            return String(localized: "May be out of date", comment: "VoiceOver value: the display is old.")
        case (false, false):
            return ""
        }
    }

    private func slotRow(height: CGFloat) -> some View {
        HStack(spacing: 6) {
            if state.slots.isEmpty {
                Text("Waiting for a Glyph hack").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(state.slots.enumerated()), id: \.offset) { index, slot in
                    VStack(spacing: 2) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(tint(slot.provenance).opacity(0.3), lineWidth: 1)
                            if let path = slot.path {
                                ZStack {
                                    GlyphArrayFrame(nodeRadius: 1.2)
                                    GlyphDiagramShape(path: path)
                                        .stroke(tint(slot.provenance),
                                                style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                                                   lineJoin: .round,
                                                                   dash: dashed(slot.provenance) ? [3, 2] : []))
                                }
                                .padding(3)
                            } else {
                                Text(verbatim: "?").font(.caption.bold()).foregroundStyle(tint(slot.provenance))
                            }
                        }
                        .frame(height: height)
                        .overlay(alignment: .topTrailing) {
                            if let check = slot.inputCheck, check.showsSymbol {
                                Text(verbatim: check.verdict.symbol).font(.caption.bold())
                                    .foregroundStyle(check.verdict == .differs ? Color.red : Color.secondary)
                                    .padding(3).background(.black, in: Circle())
                            }
                        }
                        .overlay {
                            if slot.inputCheck?.verdict == .differs {
                                RoundedRectangle(cornerRadius: 6).stroke(.red, lineWidth: 2)
                            }
                        }
                        .accessibilityLabel(slot.inputCheck?.message(slotNumber: index + 1) ?? slot.name ?? "")
                        Text(slot.name ?? "—")
                            .font(.system(size: 8))
                            .foregroundStyle(tint(slot.provenance))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
            }
        }
    }

    /// Observed slots out of however many the game showed. Never a percentage:
    /// there is no measured probability anywhere in this model.
    private var progress: String {
        guard let expected = state.expectedSlotCount else { return "\(state.observedCount)/?" }
        return "\(state.observedCount)/\(expected)"
    }

    private var footnote: String {
        if state.isProvisional {
            return String(localized: "Shapes as seen, not yet a confirmed sequence",
                          comment: "Island footnote while the display is only showing what it sees.")
        }
        // Only while the player is drawing, and only while the slot's own mark
        // is shown: a match stops being news when its check mark expires.
        let shownChecks = state.slots.enumerated().compactMap { index, slot in
            slot.inputCheck.flatMap { $0.showsSymbol ? (slotNumber: index + 1, check: $0) : nil }
        }
        if state.phase == TrackingState.input.rawValue,
           let latest = shownChecks.max(by: { $0.check.sourceTime < $1.check.sourceTime }) {
            return latest.check.message(slotNumber: latest.slotNumber)
        }
        switch state.predictionState {
        case "unavailable":
            return String(localized: "Predictions off", comment: "Island footnote: no sequence list is loaded.")
        case "unobserved":
            return String(localized: "Waiting for the first Glyph", comment: "Island footnote.")
        case "ambiguous":
            return String(localized: "\(state.candidateCount) sequences still possible",
                          comment: "Island footnote: how many sequences fit what has been seen.")
        case "resolved":
            return String(localized: "One sequence matches what was seen", comment: "Island footnote.")
        case "contradicted":
            return String(localized: "Doesn't match any known sequence", comment: "Island footnote.")
        case "lengthConflict":
            return String(localized: "Length doesn't fit what was seen",
                          comment: "Island footnote: the number of slots disagrees with the Glyphs seen.")
        default: return state.predictionState
        }
    }

    private func tint(_ provenance: GlyphActivityContentState.Slot.Provenance) -> Color {
        switch provenance {
        // Collected Glyphs take the theme's accent (the default lavender
        // unless a theme is chosen); amber, cyan and red carry meaning.
        case .observed: return AppTheme.mirrored.glyphAccent
        case .observing: return Color(red: 1.00, green: 0.78, blue: 0.30)
        case .predicted: return Color(red: 0.35, green: 0.75, blue: 0.90)
        case .uncertain, .missing: return Color(red: 0.90, green: 0.35, blue: 0.35)
        case .pending: return .secondary
        }
    }

    private func dashed(_ provenance: GlyphActivityContentState.Slot.Provenance) -> Bool {
        provenance != .observed
    }
}

extension GlyphActivityViews {
    /// The Dynamic Island's views: expanded, compact, minimal and the keyline
    /// draw `islandContent`, which leaves a hack out under Show on the
    /// Island's Countdown only. The Lock Screen is built from the content
    /// itself.
    init(island state: GlyphActivityContentState, isStale: Bool) {
        self.init(state: state.islandContent, isStale: isStale)
    }
}

private extension View {
    /// Live Activity updates animate by default. On a phone, every update to
    /// the compact Island, even one that changed nothing visible, slid its
    /// content about 4 points right and back over 0.3 s, and a new Glyph
    /// cross-faded with the old one. Unless the player turns the animation on,
    /// these presentations switch instantly.
    ///
    /// Apply it directly to a `Group` of conditional branches, before any
    /// `.frame` or other wrapper: only then does each branch get the identity
    /// transition when it is inserted or removed.
    @ViewBuilder
    func updateAnimation(_ state: GlyphActivityContentState) -> some View {
        if state.animatesUpdates {
            self
        } else {
            contentTransition(.identity)
                .transition(.identity)
                .animation(nil, value: state)
        }
    }
}
