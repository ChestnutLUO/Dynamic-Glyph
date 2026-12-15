import Foundation

extension CountdownKind {
    /// The SF Symbol each display draws for this kind, so the floating
    /// window and the Live Activity tell a portal from the drone the same
    /// way. Both exist from iOS 18, the app's oldest system.
    public var symbolName: String {
        switch self {
        case .portal: return "mappin.and.ellipse"
        case .drone: return "drone.fill"
        case .burnout: return "flame.fill"
        }
    }

    /// A long cooldown, apart from the next hack's: the drone's timer, up to
    /// an hour, or a burned-out portal's reset, up to four hours. Long
    /// cooldowns get their own reminder and are hidden from the displays
    /// unless the player shows them; a burnout is never shown on them.
    public var isLong: Bool { self != .portal }
}

/// A running countdown placed on the wall clock, for the displays and the
/// reminder. `id` stays the same for as long as the countdown runs.
public struct PlacedCountdown: Sendable, Equatable {
    public let id: String
    public let kind: CountdownKind
    public let end: Date

    public init(id: String, kind: CountdownKind, end: Date) {
        self.id = id
        self.kind = kind
        self.end = end
    }
}

/// The countdown a display's clock counts at one moment, and how many other
/// portal countdowns still run.
public struct CountdownShown: Sendable, Equatable, Hashable {
    public let kind: CountdownKind
    public let end: Date
    /// Other portal countdowns; the drone is never counted.
    public let othersRunning: Int

    public init(kind: CountdownKind, end: Date, othersRunning: Int) {
        self.kind = kind
        self.end = end
        self.othersRunning = othersRunning
    }

    /// The clock's countdown in `countdowns` at `date`, in any order: the
    /// portal countdown that ends first, or the drone when no portal
    /// countdown runs, even when the drone ends sooner. The next hack is a
    /// portal's; the drone, up to an hour, is apart from them, as the
    /// floating window draws it (`WindowCountdown`). Nil when none runs.
    public static func first(in countdowns: [PlacedCountdown], at date: Date) -> CountdownShown? {
        let running = countdowns.filter { $0.end > date }
        let portals = running.filter { $0.kind == .portal }
        if let nearest = portals.min(by: { $0.end < $1.end }) {
            return CountdownShown(kind: .portal, end: nearest.end, othersRunning: portals.count - 1)
        }
        return running.filter { $0.kind == .drone }.min(by: { $0.end < $1.end })
            .map { CountdownShown(kind: .drone, end: $0.end, othersRunning: 0) }
    }
}

/// What the Live Activity shows of the next hack countdowns at one moment.
///
/// The portal countdowns are bands on one bar on the five minute scale
/// (`CountdownScale`), the nearest first, at most `bandCap`, and "+N" for the
/// rest. The drone is off that scale: a small clock beside the portals, or,
/// alone, the large clock on an hour of its own; it never alerts and is never
/// ready. When portal countdowns run out the Live Activity says "Ready" for
/// `readySeconds` (`PortalReady`), and the nearest portal countdown's last
/// `alertSeconds` are drawn in the alert colour.
///
/// The system draws every time and every bar between updates. What is left
/// changes only at the moments `nextChange(in:ready:after:)` names, so an
/// update at each of them and at no other time keeps the Live Activity true.
public struct IslandCountdown: Sendable, Equatable, Hashable {
    /// Bands on the bar; further portal countdowns are "+N".
    public static let bandCap = 4
    public static let alertSeconds = Double(WindowCountdown.alertSeconds)
    /// How long "Ready" shows; portal countdowns that end within this time of
    /// one another share one Ready, and one reminder.
    public static let readySeconds = Double(WindowCountdown.readySeconds)

    /// The portal countdowns' ends, nearest first, at most `bandCap`.
    public let portalEnds: [Date]
    /// Portal countdowns running beyond `portalEnds`.
    public let portalsBeyond: Int
    public let droneEnd: Date?
    /// While set, "Ready" shows in the clock's place.
    public let readyUntil: Date?
    /// The nearest portal countdown is in its last `alertSeconds`.
    public let isAlert: Bool
    /// The drone alone is drawn on an hour of its own, as while long
    /// cooldowns are shown; otherwise on the portals' five minutes, since
    /// it is then shown only once under five minutes are left. Always true
    /// without a drone, where the scale means nothing, so that the same
    /// countdown has one form whatever the setting.
    public let droneOnHourScale: Bool

    /// Nil when there is nothing to show. Ends past `bandCap` are counted in
    /// `portalsBeyond`; the alert needs a portal countdown and no Ready.
    public init?(portalEnds: [Date], portalsBeyond: Int = 0, droneEnd: Date?, readyUntil: Date? = nil,
                 isAlert: Bool = false, droneOnHourScale: Bool = true) {
        let ends = portalEnds.sorted()
        guard !ends.isEmpty || droneEnd != nil || readyUntil != nil else { return nil }
        self.portalEnds = Array(ends.prefix(Self.bandCap))
        self.portalsBeyond = max(0, portalsBeyond) + max(0, ends.count - Self.bandCap)
        self.droneEnd = droneEnd
        self.readyUntil = readyUntil
        self.isAlert = isAlert && readyUntil == nil && !ends.isEmpty
        self.droneOnHourScale = droneOnHourScale || droneEnd == nil
    }

    /// What `countdowns` show at `date`. During a Ready the portal
    /// countdowns that end within it are ready too and have no band, so
    /// their ends change nothing until the Ready ends.
    public init?(_ countdowns: [PlacedCountdown], ready: PortalReady, droneOnHourScale: Bool = true, at date: Date) {
        let readyUntil = ready.isShown(at: date) ? ready.until : nil
        let portals = countdowns.filter { $0.kind == .portal && $0.end > (readyUntil ?? date) }
        let drone = countdowns.filter { $0.kind == .drone && $0.end > date }.min { $0.end < $1.end }
        let clock = CountdownShown.first(in: portals + (drone.map { [$0] } ?? []), at: date)
        let alert = clock.map { $0.kind == .portal && $0.end.timeIntervalSince(date) <= Self.alertSeconds } ?? false
        self.init(portalEnds: portals.map(\.end), droneEnd: drone?.end, readyUntil: readyUntil, isAlert: alert,
                  droneOnHourScale: droneOnHourScale)
    }

    /// What the large clock counts: the nearest portal countdown, or the
    /// drone when no portal countdown has a band.
    public var shown: CountdownShown? {
        if let nearest = portalEnds.first {
            return CountdownShown(kind: .portal, end: nearest, othersRunning: portalEnds.count - 1 + portalsBeyond)
        }
        return droneEnd.map { CountdownShown(kind: .drone, end: $0, othersRunning: 0) }
    }

    /// The first moment after `date` at which what `countdowns` show can
    /// change by itself: a countdown's end, ten seconds before the nearest
    /// portal countdown's end, or the end of a Ready. Nil when none is to
    /// come. Some of these change nothing that is shown, such as an end
    /// within a Ready; comparing the content before and after tells.
    public static func nextChange(in countdowns: [PlacedCountdown], ready: PortalReady, after date: Date) -> Date? {
        var moments = countdowns.map(\.end)
        if let until = ready.until { moments.append(until) }
        if let nearest = countdowns.filter({ $0.kind == .portal && $0.end > date }).min(by: { $0.end < $1.end }) {
            moments.append(nearest.end.addingTimeInterval(-Self.alertSeconds))
        }
        return moments.filter { $0 > date }.min()
    }
}

/// When the Live Activity says "Ready": for `IslandCountdown.readySeconds`
/// from the end of a portal countdown that ran out. An end within that time
/// shares it, so portals that end together get one Ready.
public struct PortalReady: Sendable, Equatable {
    /// When the latest Ready ends. Kept after it, so that a later end can be
    /// told from one that shares it.
    public private(set) var until: Date?

    public init() {}

    public func isShown(at date: Date) -> Bool { until.map { date < $0 } ?? false }

    /// The running countdowns went from `previous` to `current` at `date`. A
    /// portal countdown that left once its end had passed ran out. One that
    /// left before its end was taken away and is not ready. The list hears of
    /// an end a moment after it, so an end up to half a second ahead counts
    /// as passed.
    public mutating func update(from previous: [PlacedCountdown], to current: [PlacedCountdown], at date: Date) {
        let kept = Set(current.map(\.id))
        let ranOut = previous.filter {
            $0.kind == .portal && !kept.contains($0.id) && $0.end <= date.addingTimeInterval(0.5)
        }
        for end in ranOut.map(\.end).sorted() where until.map({ end > $0 }) ?? true {
            until = end.addingTimeInterval(IslandCountdown.readySeconds)
        }
    }
}

/// The one scale both displays draw a countdown on: its full length is
/// always five minutes. A ruler, not an estimate of any cooldown: the app
/// reads when a cooldown ends, never when it began.
public enum CountdownScale {
    public static let seconds = 300

    /// How much of the scale `seconds` left fill: 0 when the countdown has
    /// ended, 1 with five minutes or more left.
    public static func fraction(seconds: Int) -> Double {
        Double(min(max(seconds, 0), Self.seconds)) / Double(Self.seconds)
    }

    /// The dates a system-drawn bar drains over to stay on this scale: full
    /// until five minutes before `end`, empty at `end`.
    public static func interval(endingAt end: Date) -> ClosedRange<Date> {
        end.addingTimeInterval(-Double(seconds))...end
    }
}

/// What the floating window shows of the next hack countdowns at one moment,
/// in whole seconds, so that the window redraws once a second while it shows
/// one, whatever its style (`FloatingCountdownStyle`).
///
/// The portal countdowns are drawn on the five minute scale and the nearest
/// one is the clock. The drone, up to an hour, is drawn only when no portal
/// countdown runs, and never alerts: on an hour of its own while long
/// cooldowns are shown, and otherwise, shown only once under five minutes
/// are left, on the portals' five minutes. A portal countdown that has just
/// ended is kept for `readySeconds`, for the colour style's flash.
public struct WindowCountdown: Sendable, Equatable {
    /// The running portal countdowns' seconds left, nearest first.
    public let portalSeconds: [Int]
    /// The drone's seconds left, when its countdown runs.
    public let droneSeconds: Int?
    /// Whole seconds since a portal countdown ended, while that is less than
    /// `readySeconds`.
    public let secondsReady: Int?
    /// The drone alone is drawn on an hour, not on five minutes. Always
    /// true without a drone, as for `IslandCountdown`.
    public let droneOnHourScale: Bool

    /// The last seconds of a portal countdown, drawn in the alert colour.
    public static let alertSeconds = 10
    /// How long the window marks a portal ready once its countdown ends.
    public static let readySeconds = 3

    /// Nil when there is nothing to draw.
    public init?(portalSeconds: [Int], droneSeconds: Int?, secondsReady: Int? = nil, droneOnHourScale: Bool = true) {
        let ready = secondsReady.flatMap { (0..<Self.readySeconds).contains($0) ? $0 : nil }
        guard !portalSeconds.isEmpty || droneSeconds != nil || ready != nil else { return nil }
        self.portalSeconds = portalSeconds.sorted()
        self.droneSeconds = droneSeconds
        self.secondsReady = ready
        self.droneOnHourScale = droneOnHourScale || droneSeconds == nil
    }

    /// The countdowns in `countdowns` that run at `date`, and the latest of
    /// `endedPortals`, the ends of portal countdowns that have run out; nil
    /// when nothing is to be drawn.
    ///
    /// The clock's countdown is counted as the game counts, rounded up. The
    /// rest is counted from the moment that clock last ticked, not from
    /// `date`: each ends at its own fraction of a second, and counted on its
    /// own would redraw the window several times a second.
    public init?(_ countdowns: [PlacedCountdown], endedPortals: [Date] = [], droneOnHourScale: Bool = true,
                 at date: Date) {
        let running = countdowns.filter { $0.end > date }.sorted { $0.end < $1.end }
        let portals = running.filter { $0.kind == .portal }
        let drone = running.first { $0.kind == .drone }
        let clock = portals.first ?? drone
        let clockSeconds = clock.map { Int($0.end.timeIntervalSince(date).rounded(.up)) } ?? 0
        let tick = clock.map { $0.end.addingTimeInterval(-Double(clockSeconds)) } ?? date
        // A thousandth of a second under, so an end a whole number of
        // seconds after the clock's is not pushed a second further by
        // rounding.
        func seconds(_ countdown: PlacedCountdown) -> Int {
            countdown.id == clock?.id
                ? clockSeconds : max(1, Int((countdown.end.timeIntervalSince(tick) - 0.001).rounded(.up)))
        }
        let ready = endedPortals.filter { $0 <= date }.max().map {
            max(0, Int((tick.timeIntervalSince($0) + 0.001).rounded(.down)))
        }
        self.init(portalSeconds: portals.map(seconds), droneSeconds: drone.map(seconds), secondsReady: ready,
                  droneOnHourScale: droneOnHourScale)
    }

    /// The seconds the drone alone fills the scale with, and the parts the
    /// blocks style cuts it in: twelve of five minutes, or five of one.
    public var droneScaleSeconds: Int { droneOnHourScale ? 3600 : CountdownScale.seconds }
    public var droneScaleParts: Int { droneOnHourScale ? 12 : 5 }

    /// Whether any countdown runs; false while only a ready portal is marked.
    public var isRunning: Bool { !portalSeconds.isEmpty || droneSeconds != nil }

    /// What the clock counts: the nearest portal countdown, or the drone when
    /// no portal countdown runs.
    public var clockKind: CountdownKind { portalSeconds.isEmpty ? .drone : .portal }
    public var clockSeconds: Int { portalSeconds.first ?? droneSeconds ?? 0 }

    /// The other portal countdowns, the "+N" beside the clock. The drone is
    /// not counted: it is drawn only when no portal countdown runs.
    public var othersRunning: Int { max(0, portalSeconds.count - 1) }

    /// In the nearest portal countdown's last `alertSeconds`.
    public var isAlert: Bool { portalSeconds.first.map { $0 <= Self.alertSeconds } ?? false }

    /// Whether the ready flash is lit this second: on, off, on.
    public var flashes: Bool { secondsReady.map { $0 % 2 == 0 } ?? false }

    /// "1:58", or "1:02:03" past an hour: digits and colons, the same in
    /// every language.
    public static func clockText(_ seconds: Int) -> String {
        let hours = seconds / 3600, minutes = seconds / 60 % 60, rest = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", seconds / 60, rest)
    }

    public var renderKey: String {
        portalSeconds.map(String.init).joined(separator: ",") + "|" + (droneSeconds.map(String.init) ?? "-")
            + "|" + (secondsReady.map(String.init) ?? "-") + (droneOnHourScale ? "" : "|d5")
    }
}

/// When the window's portal countdowns ran out, for `WindowCountdown`'s
/// ready mark, from the lists of running countdowns the window is given.
public struct EndedPortals: Sendable, Equatable {
    public private(set) var ends: [Date] = []

    public init() {}

    /// The window's list went from `previous` to `current` at `date`. A
    /// portal countdown that left once its end had passed ran out. One that
    /// left before its end was taken away, as when the setting is turned off
    /// or capture stops, and takes every ready mark with it. The list hears
    /// of an end a moment after it, so an end up to half a second ahead
    /// counts as passed.
    public mutating func update(from previous: [PlacedCountdown], to current: [PlacedCountdown], at date: Date) {
        let kept = Set(current.map(\.id))
        let removed = previous.filter { !kept.contains($0.id) }
        if removed.contains(where: { $0.end > date.addingTimeInterval(0.5) }) {
            ends = []
        } else {
            ends += removed.filter { $0.kind == .portal }.map(\.end)
        }
        forget(at: date)
    }

    /// Drops the ends no ready mark can still come from at `date`.
    public mutating func forget(at date: Date) {
        ends.removeAll { date.timeIntervalSince($0) >= Double(WindowCountdown.readySeconds) + 1 }
    }
}

/// Tells, frame by frame, whether the hack on screen is over: before any
/// hack, and from the hack's end until the next one begins.
///
/// The state alone cannot say. Once the completion screen goes, the tracker
/// reports `interrupted`, as it does when the game is lost in the middle of a
/// hack. A hack ends with its completion screen or with its result panel,
/// whichever is read first: with the floating window over the header the
/// completion screen is never read (a field session), and
/// the tracker can still be holding the input phase when the result panel
/// comes.
public struct HackEndWatch: Sendable {
    /// The hack that ended last, and its session: a new capture session
    /// numbers its hacks from the start again.
    private var closed: (session: CaptureSessionID, hackID: Int)?

    public init() {}

    /// `resultPanelSeen`: the result panel of hack `hackID` has been read.
    /// A hack that is presenting again, or a new hack, is never over.
    public mutating func isOver(state: TrackingState, session: CaptureSessionID, hackID: Int,
                                resultPanelSeen: Bool) -> Bool {
        if state == .completed || (resultPanelSeen && state != .command && state != .presenting) {
            closed = (session, hackID)
        }
        switch state {
        case .inactive, .completed:
            return true
        case .command, .presenting:
            return false
        case .input, .interrupted:
            return closed.map { $0.session == session && $0.hackID == hackID } ?? false
        }
    }
}
