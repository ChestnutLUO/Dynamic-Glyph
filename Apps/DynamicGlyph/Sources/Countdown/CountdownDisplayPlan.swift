import Foundation
import GlyphRecognition

/// What the next hack countdown's displays are told, and when, on a clock
/// handed to it: the floating window's list of running countdowns, the Live
/// Activity's content (`IslandCountdown`) with the reminder's alert, and the
/// next moment either changes by itself. `HackCountdownPresenter` runs it on
/// the wall clock, the tests on a made-up one.
///
/// The Live Activity gets an update only when its content changes or a
/// reminder is due. For a portal countdown that is when it is first read,
/// ten seconds before its end (orange), at the reminder, at its end (Ready)
/// and three seconds later; the reminder at a lead of ten seconds is the
/// orange update itself, and countdowns that end within three seconds of
/// one another share their Ready and their reminder. The drone's countdown
/// costs one update when read and one when it ends. In between the system
/// draws every time and bar. The window hears of every change of the list,
/// as before, and counts its own seconds.
///
/// During a hack (`setFrame`) the Live Activity hears nothing from the
/// countdowns: no content and no alert. While the Island is busy after it,
/// with the hack's result or its gear, the content is sent again but still
/// no alert: an alert opens the Island, and it opened over the result panel
/// (a field session, a reminder due 0.3 s after the input ended). A
/// reminder that falls due in either is held, and once the Island is free
/// one update carries the countdowns as they are then, with one alert for
/// every reminder held: the seconds left to the nearest still running. A
/// held reminder whose countdown has ended by then gives no alert: the
/// player has just hacked, and Ready shows it. One whose countdown is
/// dropped before its end, withdrawn or replaced, is dropped with it. The
/// floating window hears of every change throughout.
///
/// With the alert off (`setAlerts`) no reminder is planned at all: the
/// countdown, its orange and Ready are sent as before, and the Island never
/// opens for them.
///
/// Long cooldowns, the drone's timer and a burned-out portal's reset, are a
/// group of their own. With Show long cooldowns off, a drone countdown is
/// left out of both displays while five minutes or more are left, and shown
/// from then on as any countdown under five minutes is, under the Next hack
/// reminder setting. A burnout first read with more than five minutes left
/// is never shown, whatever the settings: up to four hours, it would hold
/// the short bar's place for nothing. One first read with five minutes or
/// less left is a short cooldown, shown and reminded of as a portal's. A
/// long cooldown first read with more than five minutes left is `found`,
/// once, whatever the settings, for the long-cooldown reminder
/// (`LongCooldownPrompt`).
struct CountdownDisplayPlan {
    /// A long cooldown with more than this left is hidden while long
    /// cooldowns are not shown, and found when first read.
    static let longSeconds: TimeInterval = 300
    /// A long-cooldown question waits this long after a short cooldown's
    /// alert went out.
    static let shortAlertBusySeconds: TimeInterval = 10

    struct ActivityUpdate: Equatable {
        let countdown: IslandCountdown?
        /// The reminder, when this update is to alert.
        let reminder: CountdownReminderPlan.Reminder?
    }

    struct Output: Equatable {
        /// The window's list, when it changed.
        var window: [PlacedCountdown]?
        /// For the Live Activity, when its content changed or a reminder is due.
        var activity: ActivityUpdate?
        /// When to `advance` next; nil when nothing changes by itself.
        var nextWake: Date?
        /// Long cooldowns read for the first time with five minutes or more
        /// left.
        var found: [PlacedCountdown] = []
    }

    private(set) var isEnabled: Bool
    private(set) var lead: Int
    /// Whether a reminder alerts, opening the Island with a sound.
    private(set) var alerts: Bool
    private(set) var showsLongCooldowns: Bool
    private var timeline = CountdownTimeline()
    private var ready = PortalReady()
    private var reminders = CountdownReminderPlan()
    /// What the displays were last told.
    private var windowList: [PlacedCountdown] = []
    private var activityCountdown: IslandCountdown?
    /// Reminders that fell due during the hack, with their countdown's end.
    private var held: [(reminder: CountdownReminderPlan.Reminder, end: Date)] = []
    /// Long cooldowns already seen, found or not, while they run.
    private var seenLong: Set<String> = []
    /// Burnouts first read with five minutes or less left, while they run:
    /// short cooldowns from then on.
    private var shortBurnouts: Set<String> = []
    /// When the last short-cooldown alert was handed to the Live Activity.
    private var lastAlert: Date?

    init(isEnabled: Bool, lead: Int, alerts: Bool = true, showsLongCooldowns: Bool = false) {
        self.isEnabled = isEnabled
        self.lead = lead
        self.alerts = alerts
        self.showsLongCooldowns = showsLongCooldowns
    }

    /// Show long cooldowns, as it applies: only while long-cooldown
    /// reminders are on.
    mutating func setShowsLongCooldowns(_ shows: Bool, at now: Date) -> Output {
        showsLongCooldowns = shows
        return advance(to: now)
    }

    /// Until when a short cooldown keeps the Island busy: its Ready, or the
    /// first ten seconds after its alert. Nil when it does not.
    func shortBusyUntil(at now: Date) -> Date? {
        let moments = [ready.isShown(at: now) ? ready.until : nil,
                       lastAlert.map { $0.addingTimeInterval(Self.shortAlertBusySeconds) }]
        return moments.compactMap { $0 }.filter { $0 > now }.max()
    }

    /// Whether `countdown` is on the displays at `now`.
    private func shows(_ countdown: PlacedCountdown, at now: Date) -> Bool {
        switch countdown.kind {
        case .portal: return isEnabled
        case .drone: return showsLongCooldowns || (isEnabled && countdown.end.timeIntervalSince(now) <= Self.longSeconds)
        case .burnout: return false
        }
    }

    mutating func receive(_ state: HackCountdownState, nowUptime: Double, now: Date) -> Output {
        timeline.receive(state, nowUptime: nowUptime, now: now)
        return advance(to: now)
    }

    /// The Next hack reminder setting. Off, the displays are told of no
    /// countdown, no reminder is planned, and no Ready carries over.
    mutating func setEnabled(_ enabled: Bool, at now: Date) -> Output {
        isEnabled = enabled
        return advance(to: now)
    }

    mutating func setLead(_ lead: Int, at now: Date) -> Output {
        self.lead = lead
        return advance(to: now)
    }

    mutating func setAlerts(_ alerts: Bool, at now: Date) -> Output {
        self.alerts = alerts
        return advance(to: now)
    }

    /// A hack is on screen, from its first Glyph until it is over
    /// (`GlyphDisplaySnapshot.hackOver`).
    private(set) var isHackRunning = false
    /// The Island is busy with the capture's own frame: a hack, its result
    /// or its gear (`GlyphDisplaySnapshot.keepsIslandBusy`).
    private(set) var isBusy = false

    mutating func setFrame(hackRunning: Bool, busy: Bool, at now: Date) -> Output {
        isHackRunning = hackRunning
        isBusy = busy
        return advance(to: now)
    }

    /// Capture started or stopped: no countdown, Ready or reminder carries
    /// over, and both displays are told so.
    mutating func reset() -> Output {
        timeline.reset()
        ready = PortalReady()
        reminders.removeAll()
        held = []
        windowList = []
        activityCountdown = nil
        seenLong = []
        shortBurnouts = []
        lastAlert = nil
        isBusy = false
        return Output(window: [], activity: ActivityUpdate(countdown: nil, reminder: nil), nextWake: nil)
    }

    /// Brings both displays up to `now`. Called when a countdown is read and
    /// at each `nextWake`; calling it at any other time sends nothing new.
    mutating func advance(to now: Date) -> Output {
        timeline.dropEnded(at: now)
        let placed = placedForDisplays(at: now)
        var output = Output()
        let long = placed.filter { $0.kind.isLong }
        output.found = long.filter {
            !seenLong.contains($0.id) && $0.end.timeIntervalSince(now) > Self.longSeconds
        }
        seenLong = Set(long.map(\.id))
        let list = placed.filter { shows($0, at: now) }
        if list != windowList { output.window = list }
        if isEnabled { ready.update(from: windowList, to: list, at: now) } else { ready = PortalReady() }
        windowList = list
        let due = reminders.update(list, lead: isEnabled && alerts ? lead : nil, at: now)
        let countdown = IslandCountdown(list, ready: ready, droneOnHourScale: showsLongCooldowns, at: now)
        let holdsAlerts = isHackRunning || isBusy
        if holdsAlerts {
            for reminder in due {
                if let running = list.first(where: { $0.id == reminder.countdownID }) {
                    held.append((reminder, running.end))
                }
            }
        }
        held.removeAll { entry in
            !isEnabled || !alerts || (entry.end > now && !list.contains { $0.id == entry.reminder.countdownID })
        }
        if !isHackRunning {
            var reminder: CountdownReminderPlan.Reminder?
            if !holdsAlerts {
                reminder = held.isEmpty ? due.first : releasedReminder(at: now)
                held = []
            }
            if reminder != nil { lastAlert = now }
            if countdown != activityCountdown || reminder != nil {
                output.activity = ActivityUpdate(countdown: countdown, reminder: reminder)
                activityCountdown = countdown
            }
        }
        // A hidden drone countdown shows once under five minutes are left, if
        // the Next hack reminder is on to show it.
        let shownLater = placed.filter { isEnabled && !shows($0, at: now) && $0.kind == .drone }
            .map { $0.end.addingTimeInterval(-Self.longSeconds) }
        output.nextWake = ([IslandCountdown.nextChange(in: list, ready: ready, after: now), reminders.nextFire,
                            shortBusyUntil(at: now)].compactMap { $0 } + shownLater)
            .filter { $0 > now }.min()
        return output
    }

    /// The running countdowns, each burnout first seen now with five minutes
    /// or less left turned into a short cooldown for as long as it runs.
    private mutating func placedForDisplays(at now: Date) -> [PlacedCountdown] {
        let running = timeline.placed
        shortBurnouts.formIntersection(running.map(\.id))
        for countdown in running where countdown.kind == .burnout && !seenLong.contains(countdown.id)
            && countdown.end.timeIntervalSince(now) <= Self.longSeconds {
            shortBurnouts.insert(countdown.id)
        }
        return running.map {
            shortBurnouts.contains($0.id) ? PlacedCountdown(id: $0.id, kind: .portal, end: $0.end) : $0
        }
    }

    /// The one alert for the reminders held: the seconds left to the nearest
    /// countdown among them with more than a second to run, and none when
    /// every one of them has ended.
    private func releasedReminder(at now: Date) -> CountdownReminderPlan.Reminder? {
        let running = held.filter { $0.end.timeIntervalSince(now) > 1 }
        guard let nearest = running.min(by: { $0.end < $1.end }) else { return nil }
        return CountdownReminderPlan.Reminder(countdownID: nearest.reminder.countdownID, fire: now,
                                              secondsBefore: Int(nearest.end.timeIntervalSince(now).rounded(.up)))
    }
}
