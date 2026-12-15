import Foundation
import GlyphRecognition

/// The Live Activity's changing content.
///
/// Deliberately small and self-contained. The widget extension runs in its own
/// process and cannot read the app's Documents folder, so it cannot look a
/// Glyph up in the shape table; each slot therefore carries the node walk that
/// draws it — at most eight characters — and the extension needs nothing else.
/// No image buffers and no tables are ever sent.
///
/// Kept apart from `GlyphActivityAttributes` so it needs no ActivityKit and the
/// app's tests, which run where ActivityKit cannot be linked, can build it.
struct GlyphActivityContentState: Codable, Hashable {
    /// One slot, already reduced to what a renderer needs.
    struct Slot: Codable, Hashable {
        enum Provenance: String, Codable, Hashable {
            /// Held across an independently verified boundary.
            case observed
            /// Visible now, not yet part of the sequence.
            case observing
            /// From the sequence table, not seen.
            case predicted
            /// Evidence existed but did not settle.
            case uncertain
            /// The boundary passed with nothing legible.
            case missing
            /// Not reached yet, and nothing predicts it.
            case pending
        }

        var provenance: Provenance
        var name: String?
        /// The node walk, as the shape table encodes it, e.g. "0568a975".
        /// Nil when there is nothing to draw.
        var shape: String?
        var inputCheck: InputCheckDisplay? = nil

        var path: GlyphPath? { shape.flatMap(GlyphPath.init(encoded:)) }
    }

    var slots: [Slot]
    /// `TrackingState` raw value.
    var phase: String
    /// The single line the other surfaces show, built in one place so they
    /// cannot disagree about how certain the display is.
    var statusLine: String
    /// `PredictionState` raw value.
    var predictionState: String
    var candidateCount: Int
    var expectedSlotCount: Int?
    /// The Glyph to draw now and the one after it, already reduced. Empty
    /// whenever nothing honest can be said; never padded to fill the space.
    var upcoming: [Slot] = []
    /// One-based slot the player is on, present only with `upcoming`.
    var inputSlotNumber: Int?
    /// The slot indicators have been hidden, by a window or a banner, for
    /// longer than a glance between frames.
    var indicatorsObstructed = false
    /// `StatusTone` raw value: the colour of the Picture in Picture edge for
    /// the same moment, which the Island's keyline repeats.
    var statusTone = StatusTone.idle.rawValue
    var hackID: Int
    var revision: Int
    /// The display is not claiming these slots are the required sequence.
    var isProvisional: Bool
    /// The player's choice, carried here because the extension cannot read
    /// the app's settings. Off, the compact Island switches without the
    /// system's update animation, which slides it a few points on every
    /// update and read as shaking.
    var animatesUpdates = false
    /// Optional for compatibility with an activity started by an older build.
    var gear: GearDropDisplay? = nil
    /// The next hack countdowns, when the Next hack reminder setting shows
    /// them (`IslandCountdown`): the portal countdowns' ends with a band,
    /// nearest first, how many more run, the drone's end, when "Ready" ends
    /// and whether the nearest is in its last ten seconds. Plain optionals,
    /// absent when not in use, so content without a countdown is encoded as
    /// before and content from an older build decodes. Some earlier builds
    /// wrote `countdownEnd`, `countdownKind` and
    /// `countdownsRunning`; they are ignored, and such content shows no
    /// countdown: its app had stopped capturing when this build replaced it.
    var portalEnds: [Date]? = nil
    var portalsBeyond: Int? = nil
    var droneEnd: Date? = nil
    var readyUntil: Date? = nil
    var countdownAlert: Bool? = nil
    /// The drone is drawn on five minutes, not an hour
    /// (`IslandCountdown.droneOnHourScale`). Nil for an hour, as before it
    /// existed.
    var droneOnFiveMinutes: Bool? = nil

    var countdown: IslandCountdown? {
        get {
            IslandCountdown(portalEnds: portalEnds ?? [], portalsBeyond: portalsBeyond ?? 0, droneEnd: droneEnd,
                            readyUntil: readyUntil, isAlert: countdownAlert == true,
                            droneOnHourScale: droneOnFiveMinutes != true)
        }
        set {
            portalEnds = newValue.flatMap { $0.portalEnds.isEmpty ? nil : $0.portalEnds }
            portalsBeyond = newValue.flatMap { $0.portalsBeyond > 0 ? $0.portalsBeyond : nil }
            droneEnd = newValue?.droneEnd
            readyUntil = newValue?.readyUntil
            countdownAlert = newValue?.isAlert == true ? true : nil
            droneOnFiveMinutes = newValue?.droneEnd != nil && newValue?.droneOnHourScale == false ? true : nil
        }
    }

    /// A long cooldown's question, or the answer to it, while the Island
    /// shows one (`LongCooldownPrompt`). Nil otherwise, and in content from
    /// an older build.
    var longCooldown: LongCooldownDisplay? = nil

    /// True while no hack runs: before the first, and from a hack's
    /// completion screen until the next hack begins (`HackEndWatch`). After
    /// the completion screen `phase` reads `interrupted`, as it does when the
    /// game is lost mid-hack, so the phase alone cannot say. Nil otherwise,
    /// and in content from an older build, which then falls back on `phase`.
    var hackOver: Bool? = nil

    /// No hack on screen: `hackOver`, or for content without it the phase.
    var isHackOver: Bool {
        hackOver == true || phase == TrackingState.inactive.rawValue || phase == TrackingState.completed.rawValue
    }

    /// "Countdown only" under Show on the Island, while the floating window
    /// is open (`IslandDisplayMode.hidesGlyphs`): the Island's presentations
    /// leave a running hack out (`islandContent`). The Lock Screen is the
    /// same activity's other view and still gets everything, so the content
    /// itself is the full hack. Nil otherwise, so the default's content
    /// encodes as before, and content from an older build decodes and shows
    /// the Glyphs.
    var islandCountdownOnly: Bool? = nil

    /// Set by `islandContent` alone, never sent (it is not among the coding
    /// keys): a hack runs and the Island leaves its Glyphs to the floating
    /// window. With nothing counting down, the Island says so
    /// (`MainContent.glyphsInFloatingWindow`), and the compact and minimal
    /// Island keep only the idle mark.
    var glyphsInFloatingWindow = false

    /// Every stored property but `glyphsInFloatingWindow`, under its own name,
    /// so the content is encoded exactly as before it existed.
    private enum CodingKeys: String, CodingKey {
        case slots, phase, statusLine, predictionState, candidateCount, expectedSlotCount, upcoming,
             inputSlotNumber, indicatorsObstructed, statusTone, hackID, revision, isProvisional,
             animatesUpdates, gear, portalEnds, portalsBeyond, droneEnd, readyUntil, countdownAlert,
             droneOnFiveMinutes, longCooldown, hackOver, islandCountdownOnly
    }

    /// A hack is on screen and the Island leaves it out.
    var islandHidesHack: Bool { islandCountdownOnly == true && !isHackOver }

    /// What the Dynamic Island's presentations draw: expanded, compact,
    /// minimal and the keyline. While `islandHidesHack`, no tiles, guidance,
    /// slot ring or count: the countdown shows as it does once a hack is
    /// over, and with nothing counting down the expanded Island says the
    /// Glyphs are in the floating window while the compact and minimal
    /// Island keep only the idle mark. A gear panel read in the middle of a
    /// hack keeps its status and colour, as in the default. Otherwise the
    /// content itself.
    var islandContent: GlyphActivityContentState {
        guard islandHidesHack else { return self }
        var island = self
        island.slots = []
        island.upcoming = []
        island.inputSlotNumber = nil
        island.expectedSlotCount = nil
        island.indicatorsObstructed = false
        island.isProvisional = false
        island.hackOver = true
        island.glyphsInFloatingWindow = true
        if gear == nil { island.statusTone = StatusTone.idle.rawValue }
        return island
    }

    /// What the expanded Island and the Lock Screen show.
    enum MainContent: Equatable {
        /// The hack's tiles, or the gear status, with the countdown beside
        /// the camera.
        case hack
        /// No hack running and no gear panel being read: the countdown takes
        /// the tiles' place.
        case countdown(IslandCountdown)
        /// No hack running and no countdown: the waiting text.
        case waiting
        /// A hack runs, the Island leaves its Glyphs to the floating window
        /// (`glyphsInFloatingWindow`) and nothing counts down: a line saying
        /// where the Glyphs are. Only ever in `islandContent`.
        case glyphsInFloatingWindow
        /// No hack running and no gear panel being read, and a long
        /// cooldown's question or answer to show: it takes the tiles' place,
        /// below the short countdown when one runs.
        case longCooldown(LongCooldownDisplay, IslandCountdown?)
    }

    var mainContent: MainContent {
        if let gear, gear.state != .watching { return .hack }
        guard isHackOver else { return .hack }
        if let longCooldown { return .longCooldown(longCooldown, countdown) }
        if let countdown { return .countdown(countdown) }
        // Gear-only capture keeps its status when nothing counts down, as the
        // compact Island does.
        if gear != nil { return .hack }
        return glyphsInFloatingWindow ? .glyphsInFloatingWindow : .waiting
    }

    /// Whether the compact and minimal Island show the countdown instead of
    /// the hack: only with no hack on screen, no Glyph to draw, and no gear
    /// being read. Gear-only capture between drops gives way to it. By the
    /// same rule as `mainContent`, so once a completion screen has gone the
    /// finished hack's badge does not come back.
    var compactShowsCountdown: Bool {
        guard countdown != nil, upcoming.isEmpty else { return false }
        if let gear, gear.state != .watching { return false }
        return isHackOver
    }

    /// The long cooldown's question or answer, when the compact and minimal
    /// Island show it, by the countdown's rule. Beside a short countdown it
    /// is only a small mark on the compact Island, and nothing on the
    /// minimal one: the short countdown keeps its place.
    var compactLongCooldown: LongCooldownDisplay? {
        guard let longCooldown, upcoming.isEmpty else { return nil }
        if let gear, gear.state != .watching { return nil }
        return isHackOver ? longCooldown : nil
    }

    var observedCount: Int { slots.filter { $0.provenance == .observed }.count }

    /// The countdowns, for the keys: each end to the millisecond, the count
    /// beyond, Ready and the alert. Each end is placed once per countdown,
    /// so it does not move between frames.
    private var countdownKey: String {
        guard let countdown else { return "-" }
        return countdown.portalEnds.map(Self.milliseconds).joined(separator: ",") + "+\(countdown.portalsBeyond)"
            + ":d\(Self.milliseconds(countdown.droneEnd)):r\(Self.milliseconds(countdown.readyUntil))"
            + ":a\(countdown.isAlert)" + (countdown.droneOnHourScale ? "" : ":d5")
    }

    private static func milliseconds(_ date: Date?) -> String {
        date.map { String(Int(($0.timeIntervalSinceReferenceDate * 1000).rounded())) } ?? "-"
    }

    /// Seconds this content stays true without a newer observation, after
    /// which the Island shows it as paused; nil for waiting, which claims
    /// nothing that can go out of date. Guidance and a drop's reading last
    /// briefly. Watching for gear is a claim that capture runs, so it too
    /// lapses, but slowly: renewed every 10 s, it costs few updates between
    /// drops, and the items counted so far stay shown once it has lapsed.
    var freshnessLifetime: Double? {
        if !upcoming.isEmpty { return 3 }
        guard let gear else { return nil }
        return gear.state == .watching ? 30 : 3
    }

    /// What changing would justify sending an update. Freshness and the
    /// sample counter are deliberately absent: a Live Activity that updates
    /// twenty times a second is not a display, it is a battery drain.
    /// Whether the Island leaves the hack out is in it, so the floating
    /// window opening or closing in the middle of a hack is sent; between
    /// hacks it changes nothing drawn and adds nothing.
    var semanticKey: String {
        "\(hackID)|\(phase)|\(predictionState)|\(candidateCount)|"
            + "\(expectedSlotCount ?? -1)|\(isProvisional)|\(statusLine)|"
            + "in:\(inputSlotNumber ?? -1)|covered:\(indicatorsObstructed)|tone:\(statusTone)|"
            + "animates:\(animatesUpdates)|"
            + "gear:\(gear?.renderKey ?? "-")|"
            + "countdown:\(countdownKey)|long:\(longCooldown?.renderKey ?? "-")|over:\(hackOver == true)|"
            + "next:" + upcoming.map { "\($0.provenance.rawValue):\($0.name ?? "-")" }.joined(separator: ",")
            + "|" + slots.map { "\($0.provenance.rawValue):\($0.name ?? "-"):\($0.inputCheck?.renderKey ?? "-")" }.joined(separator: ",")
            + (islandHidesHack ? "|island:countdownOnly" : "")
    }

    /// What the compact and minimal Island draw, for diagnostics only: two
    /// states with the same key look the same there, so an update between
    /// them changed nothing the player could see in those presentations.
    /// Mirrors `GlyphLiveActivity`'s compactLeading, compactTrailing, minimal
    /// and keyline. Whether the activity is stale is decided on the device by
    /// its stale date; the key carries only what changes how staleness is
    /// drawn. Not used to decide whether to send. Taken from `islandContent`,
    /// with the stale date of the content sent.
    var compactKey: String {
        islandContent.compactKey(stales: freshnessLifetime != nil)
    }

    private func compactKey(stales: Bool) -> String {
        func drawn(_ slot: Slot?) -> String {
            guard let slot else { return "none" }
            return "\(slot.provenance.rawValue):\(slot.shape ?? "?")"
        }
        let common = "tone:\(statusTone)|stales:\(stales)"
        if compactShowsCountdown, let countdown {
            // The symbol and the clock's countdown, or Ready; no bands. A
            // long cooldown's mark beside it.
            let shown = countdown.shown.map { "\($0.kind.rawValue):\(Self.milliseconds($0.end))" } ?? "-"
            return "\(common)|countdown:\(shown):ready:\(countdown.readyUntil != nil):alert:\(countdown.isAlert)"
                + ":long:\(compactLongCooldown?.phase.rawValue ?? "-")"
        }
        if let long = compactLongCooldown {
            // Its mark leading; "Remind?", the time or "Not set" trailing.
            return "\(common)|long:\(long.phase.rawValue):\(long.kind.rawValue):\(long.method?.rawValue ?? "-")"
                + ":\(Self.milliseconds(long.firstEnd))"
        }
        if let gear {
            // Gear icon both sides of the Island; the trailing value becomes
            // a dash once stale unless watching.
            return "\(common)|gear:\(gear.symbol):\(gear.compactValue):\(gear.state == .watching)"
        }
        if glyphsInFloatingWindow {
            // The idle mark leading and in the minimal Island; nothing trailing.
            return "\(common)|glyphsInFloatingWindow"
        }
        let progress = IslandProgress(self)
        let centre: String
        switch progress.centre {
        case .next: centre = "next"
        case .slot(let index): centre = "slot:" + drawn(slots[index])
        case .covered: centre = "covered"
        case .waiting(let provisional): centre = "waiting:\(provisional)"
        }
        let ring = progress.marks.map { "\($0)" }.joined(separator: ",")
        let counter = "\(observedCount)/\(expectedSlotCount.map(String.init) ?? "?")"
        return "\(common)|ring:\(ring)@\(progress.current ?? -1)|centre:\(centre)"
            + "|first:\(drawn(upcoming.first))|second:\(drawn(upcoming.dropFirst().first))"
            + "|count:\(counter)"
    }
}
