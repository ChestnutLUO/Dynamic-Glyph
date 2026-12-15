import Foundation
import GlyphRecognition

/// Takes the countdowns the capture delivers to the displays, under the Next
/// hack reminder setting, and runs `CountdownDisplayPlan` on the wall clock;
/// and the long cooldowns it finds to `LongCooldownPrompt`, under the
/// long-cooldown reminder settings.
///
/// The floating window hears when the set of countdowns changes and when one
/// ends, and counts the seconds itself. The Live Activity hears at the
/// moments the plan and the prompt name, with the reminder's or the
/// question's alert, and the system draws its times and bars in between.
/// With the Next hack reminder off the displays are told of no short
/// countdown; reading the game's countdowns goes on either way.
///
/// The moments are kept by a task that sleeps until the next one. If iOS
/// suspends the app first, it runs when the app does again: the Live
/// Activity's times stop at 0:00 meanwhile, and a reminder whose countdown
/// has ended by then is not sent. A long cooldown's reminder does not depend
/// on it: it is handed to the system when it is set.
@MainActor
final class HackCountdownPresenter {
    /// The running countdowns, for the floating window, and whether the
    /// drone alone is drawn on an hour.
    var onWindow: ((_ countdowns: [PlacedCountdown], _ droneOnHourScale: Bool) -> Void)?
    /// The Live Activity's countdown and long-cooldown content, and the
    /// alert when this update is to alert: `GlyphActivityController.updateCountdown`.
    var onActivity: ((_ countdown: IslandCountdown?, _ longCooldown: LongCooldownDisplay?,
                      _ alert: ActivityAlert?) -> Void)?
    /// Without a Live Activity, the answer the floating window shows for a
    /// few seconds in place of its waiting line; nil when there is none.
    var onWindowNotice: ((LongCooldownDisplay?) -> Void)?
    /// The long cooldowns' groups changed: to be saved, for the reminder list.
    var onClustersChanged: (([LongCooldownCluster]) -> Void)?
    /// Hands a group's reminder to the system.
    weak var scheduler: LongCooldownScheduling?
    var onEvent: ((String) -> Void)?

    var isEnabled: Bool {
        get { plan.isEnabled }
        set { if newValue != plan.isEnabled { apply(plan.setEnabled(newValue, at: Date())) } }
    }

    /// Seconds before a portal's cooldown ends that the reminder alerts.
    var lead: Int {
        get { plan.lead }
        set { if newValue != plan.lead { apply(plan.setLead(newValue, at: Date())) } }
    }

    /// Whether the reminder alerts: the Island opens by itself, with a sound.
    var alerts: Bool {
        get { plan.alerts }
        set { if newValue != plan.alerts { apply(plan.setAlerts(newValue, at: Date())) } }
    }

    /// "When found", or nil while long-cooldown reminders are off.
    var longCooldownMode: LongCooldownMode? {
        didSet {
            guard longCooldownMode != oldValue else { return }
            let now = Date()
            prompt.modeChanged(at: now)
            apply(plan.advance(to: now), at: now)
        }
    }

    /// Show long cooldowns, as it applies (only with reminders on).
    var showsLongCooldowns: Bool {
        get { plan.showsLongCooldowns }
        set {
            guard newValue != plan.showsLongCooldowns else { return }
            var output = plan.setShowsLongCooldowns(newValue, at: Date())
            // The window redraws the drone on its new scale.
            if output.window == nil { output.window = windowList }
            apply(output)
        }
    }

    /// A Live Activity is running: the only place a question can be asked.
    /// Without one, an answer shows in the floating window instead.
    var islandAvailable = false {
        didSet {
            guard islandAvailable != oldValue else { return }
            let now = Date()
            // Without the Island, Ask counts as Never: open questions end.
            if !islandAvailable { prompt.modeChanged(at: now) }
            apply(plan.advance(to: now), at: now)
        }
    }

    /// A hack is on screen (`GlyphDisplaySnapshot.hackOver` false): the Live
    /// Activity hears nothing from the countdowns until it is over.
    var isHackRunning: Bool { plan.isHackRunning }

    /// The groups still to end, for the reminder list.
    var clusters: [LongCooldownCluster] { prompt.clusters.all }

    private var plan: CountdownDisplayPlan
    private var prompt: LongCooldownPrompt
    /// The capture's own part of the Island being busy (`setFrame`).
    private var frameBusy = false
    private var windowList: [PlacedCountdown] = []
    /// What the Live Activity was last told of the long cooldown.
    private var sentLongCooldown: LongCooldownDisplay?
    /// What the floating window was last told.
    private var sentNotice: LongCooldownDisplay?
    private var lastCountdown: IslandCountdown?
    private var wake: Task<Void, Never>?

    init(isEnabled: Bool, lead: Int, alerts: Bool = true, longCooldownMode: LongCooldownMode? = nil,
         showsLongCooldowns: Bool = false, clusters: [LongCooldownCluster] = [], now: Date = Date()) {
        plan = CountdownDisplayPlan(isEnabled: isEnabled, lead: lead, alerts: alerts,
                                    showsLongCooldowns: showsLongCooldowns)
        prompt = LongCooldownPrompt(clusters: LongCooldownClusters(clusters).restored(at: now))
        self.longCooldownMode = longCooldownMode
    }

    func receive(_ state: HackCountdownState, nowUptime: Double = ProcessInfo.processInfo.systemUptime,
                 now: Date = Date()) {
        apply(plan.receive(state, nowUptime: nowUptime, now: now), at: now)
    }

    /// The frame's part of the Island: a hack running, and whether the
    /// Island is busy with it (a hack, the command or input phase, gear
    /// being read or its result), so a long cooldown's question and the
    /// next hack reminder's alert wait.
    func setFrame(hackRunning: Bool, busy: Bool, now: Date = Date()) {
        guard hackRunning != plan.isHackRunning || busy != frameBusy else { return }
        frameBusy = busy
        apply(plan.setFrame(hackRunning: hackRunning, busy: busy, at: now), at: now)
    }

    /// The player's answer to group `id`'s question, from the Island or the
    /// reminder list. Returns once its reminder is scheduled or refused.
    func answer(_ id: String, remind: Bool) async {
        let now = Date()
        log("long cooldown answer \(remind ? "remind" : "no") for \(id)")
        let effects = prompt.answer(id, remind: remind, at: now)
        apply(plan.advance(to: now), at: now)
        await perform(effects)
    }

    /// Drops the groups whose time has come, as a reminder list opens:
    /// outside capture nothing else advances the clock.
    func dropEnded() {
        let now = Date()
        apply(plan.advance(to: now), at: now)
    }

    /// A scheduled reminder was cancelled from the list, or is no longer
    /// with the system.
    func cancelled(_ id: String) {
        prompt.cancelled(id)
        let now = Date()
        apply(plan.advance(to: now), at: now)
    }

    /// Capture started or stopped: no countdown, question or short reminder
    /// carries over. Scheduled long-cooldown reminders stay with the system.
    func reset() {
        prompt.stop()
        frameBusy = false
        apply(plan.reset())
    }

    private func apply(_ output: CountdownDisplayPlan.Output) {
        apply(output, at: Date())
    }

    private func apply(_ output: CountdownDisplayPlan.Output, at now: Date) {
        if let window = output.window {
            windowList = window
            onWindow?(window, plan.showsLongCooldowns)
        }
        // Busy first, so a question found now opens hidden when the Island
        // is busy, and keeps its alert for when it first shows.
        prompt.setBusy(frameBusy || plan.shortBusyUntil(at: now) != nil, at: now)
        var effects: [LongCooldownPrompt.Effect] = []
        for found in output.found {
            log("long cooldown found: \(found.kind.rawValue), \(Int(found.end.timeIntervalSince(now))) s left")
            effects += prompt.found(found.kind, end: found.end, mode: longCooldownMode, canAsk: islandAvailable,
                                    at: now)
        }
        prompt.advance(to: now, islandRunning: islandAvailable)
        let shown = prompt.display(at: now)
        let long = islandAvailable ? shown : nil
        let notice = islandAvailable ? nil : shown
        if notice != sentNotice {
            sentNotice = notice
            log("long cooldown in the window: \(notice.map { "\($0.phase.rawValue) \($0.clusterID)" } ?? "none")")
            onWindowNotice?(notice)
        }
        // A short reminder makes the Island busy at once, so a question's
        // alert never comes in the same update as one.
        var alert = output.activity?.reminder.map { ActivityAlert.shortCooldown(secondsBefore: $0.secondsBefore) }
        if alert == nil, islandAvailable, let kind = prompt.takeAlert() { alert = .longCooldownQuestion(kind: kind) }
        if let activity = output.activity { lastCountdown = activity.countdown }
        if output.activity != nil || long != sentLongCooldown || alert != nil {
            if long?.phase != sentLongCooldown?.phase || long?.clusterID != sentLongCooldown?.clusterID {
                log("long cooldown on the Island: \(long.map { "\($0.phase.rawValue) \($0.clusterID)" } ?? "none")")
            }
            sentLongCooldown = long
            onActivity?(lastCountdown, long, alert)
        }
        saveClusters()
        scheduleWake(after: now, plan: output.nextWake)
        if !effects.isEmpty { Task { await perform(effects) } }
    }

    private func perform(_ effects: [LongCooldownPrompt.Effect]) async {
        for case .schedule(let cluster) in effects {
            let result: LongCooldownScheduleResult
            if let scheduler {
                result = await scheduler.schedule(cluster)
            } else {
                result = .notSet(.failed)
            }
            switch result {
            case .scheduled(let method, _): log("long cooldown reminder set by \(method.rawValue) for \(cluster.id)")
            case .notSet(let reason): log("long cooldown reminder not set (\(reason.rawValue)) for \(cluster.id)")
            }
            let now = Date()
            prompt.scheduled(cluster.id, result: result, at: now)
            apply(plan.advance(to: now), at: now)
        }
    }

    private var savedClusters: [LongCooldownCluster]?

    private func saveClusters() {
        let current = prompt.clusters.all
        guard current != savedClusters else { return }
        savedClusters = current
        onClustersChanged?(current)
    }

    private func scheduleWake(after now: Date, plan planWake: Date?) {
        wake?.cancel()
        wake = nil
        guard let next = [planWake, prompt.nextWake(after: now)].compactMap({ $0 }).min() else { return }
        wake = Task { [weak self] in
            // A moment late rather than early, so the moment has passed when
            // the plan looks. The default tolerance grows with the wait (0.59 s
            // late for a 10 s sleep on the simulator), which would put the
            // orange, the alert and Ready late; a fixed one keeps them within
            // a frame of the second.
            try? await Task.sleep(for: .seconds(max(0.01, next.timeIntervalSinceNow + 0.02)),
                                  tolerance: .milliseconds(30))
            guard !Task.isCancelled, let self else { return }
            let now = Date()
            self.apply(self.plan.advance(to: now), at: now)
        }
    }

    private func log(_ message: String) {
        onEvent?(message)
    }
}
