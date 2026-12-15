import ActivityKit
import Foundation
import GlyphRecognition
import GlyphRecognitionImages

/// Runs the Live Activity alongside Picture in Picture.
///
/// The two are independent display choices: if the Island lags behind a
/// presentation, Picture in Picture is still the usable surface and this one
/// can simply be turned off. Nothing here is allowed to disturb capture — every
/// failure is logged and swallowed.
@MainActor
final class GlyphActivityController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var status = "Live Activity off"
    // Diagnostics counters. Deliberately not published: each change would
    // rebuild every screen observing the engine, for numbers only the
    // Diagnostics page reads, and it is refreshed by other updates anyway.
    private(set) var updatesSent = 0
    private(set) var updatesCoalesced = 0
    /// Of `updatesSent`: those whose `semanticKey` differed from the last
    /// content sent, and those sent only to renew the stale date with the
    /// same key. The two add up to `updatesSent`.
    private(set) var updatesChangedKey = 0
    private(set) var updatesRenewalOnly = 0
    /// Of `updatesSent`: those that changed what the compact or minimal
    /// Island draws (`compactKey`), whichever of the two above they were.
    private(set) var updatesChangedCompact = 0
    /// Uptime of the last update request and of its completion, so the cost of
    /// an update can be measured rather than assumed.
    private(set) var lastUpdateMilliseconds = 0.0

    var onEvent: ((String) -> Void)?
    /// What every state is built with besides its snapshot: the animation
    /// choice, the next hack countdowns and a long cooldown's question
    /// (`updateCountdown(_:longCooldown:alert:)`) and Show on the Island with
    /// whether the floating window is open.
    private var options = ActivityContentOptions()
    /// Sent with every state; see `GlyphActivityContentState.animatesUpdates`.
    var animatesUpdates: Bool {
        get { options.animatesUpdates }
        set { options.animatesUpdates = newValue }
    }
    /// The player's choice under Settings, Dynamic Island; kept, and applied
    /// at once.
    @Published var islandDisplayMode = AppPreferences().islandDisplayMode {
        didSet {
            AppPreferences().islandDisplayMode = islandDisplayMode
            setOptions { $0.islandDisplayMode = islandDisplayMode }
        }
    }
    /// The floating window is open, from `CaptureEngine`: Countdown only
    /// applies only then. Opening or closing it in the middle of a hack sends
    /// the last frame again at once, through the schedule, with the Glyphs
    /// left out or brought back.
    var floatingWindowOpen = false {
        didSet {
            guard floatingWindowOpen != oldValue else { return }
            setOptions { $0.floatingWindowOpen = floatingWindowOpen }
        }
    }
    /// The last snapshot offered, so a countdown change between frames can
    /// be offered with it.
    private var latest: (snapshot: GlyphDisplaySnapshot, table: GlyphTable?)?

    private var activity: Activity<GlyphActivityAttributes>?
    private var schedule = ActivityUpdateSchedule<GlyphActivityAttributes.ContentState>()
    private var flushTask: Task<Void, Never>?
    /// Keys of the content last handed to the system, for the counters above.
    private var lastSentKey: String?
    private var lastSentCompactKey: String?
    /// How long a "draw this now" claim stays good if our updates stop
    /// arriving. Long enough to cover the throttle and a slow system update,
    /// short enough that it cannot outlive the slot it refers to by much.

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Ends anything left over from a previous launch. An activity still on the
    /// Lock Screen after a crash would imply capture is running when it is not.
    func reconcileLeftovers() {
        let leftovers = Activity<GlyphActivityAttributes>.activities
        guard !leftovers.isEmpty else { return }
        log("ending \(leftovers.count) leftover activities from a previous launch")
        for stale in leftovers {
            Task { await stale.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func start(with snapshot: GlyphDisplaySnapshot, table: GlyphTable?) {
        guard activity == nil else { return }
        guard areActivitiesEnabled else {
            status = "Live Activities are turned off for this app"
            log("activities disabled")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let state = options.content(snapshot, table: table, atUptime: now)
        let expiry = state.freshnessLifetime.map { snapshot.evidenceArrivalUptime + $0 }
        do {
            activity = try Activity.request(
                attributes: GlyphActivityAttributes(captureSessionID: snapshot.captureSessionID.rawValue),
                content: ActivityContent(state: state, staleDate: expiry.map {
                    Date().addingTimeInterval($0 - now)
                }))
            schedule = ActivityUpdateSchedule()
            schedule.didSend(key: state.semanticKey, at: now)
            latest = (snapshot, table)
            lastSentKey = state.semanticKey
            lastSentCompactKey = state.compactKey
            isRunning = true
            status = "Live Activity running"
            log("started")
        } catch {
            // An unsupported device or a refused request must not stop capture.
            status = "Live Activity could not start: \(error.localizedDescription)"
            log("start failed: \(error)")
        }
    }

    func update(_ snapshot: GlyphDisplaySnapshot, table: GlyphTable?) {
        update(snapshot, table: table, alert: nil)
    }

    /// Takes `snapshot` as the latest frame without offering it, for the
    /// countdown update that follows at once to carry.
    func takeLatest(_ snapshot: GlyphDisplaySnapshot, table: GlyphTable?) {
        guard activity != nil else { return }
        latest = (snapshot, table)
    }

    /// `alert`: this state carries a reminder's or a question's alert.
    private func update(_ snapshot: GlyphDisplaySnapshot, table: GlyphTable?, alert: ActivityAlert?) {
        guard activity != nil else { return }
        latest = (snapshot, table)
        let now = ProcessInfo.processInfo.systemUptime
        let state = options.content(snapshot, table: table, atUptime: now)
        let expiry = state.freshnessLifetime.map { snapshot.evidenceArrivalUptime + $0 }
        let pace: ActivityUpdateSchedule<GlyphActivityAttributes.ContentState>.Pace =
            snapshot.state == .input ? .input : state.gear?.state == .watching ? .watching : .standard
        guard let delay = schedule.offer(state, key: state.semanticKey, freshUntil: expiry, at: now,
                                         pace: pace, alert: alert) else {
            flushTask?.cancel()
            flushTask = nil
            return
        }
        if delay > 0 {
            updatesCoalesced += 1
            schedulePendingFlush(after: delay)
            return
        }
        flush(at: now)
    }

    /// The next hack countdowns or a long cooldown's question changed
    /// (`HackCountdownPresenter` says when), or an alert is due. Offered at
    /// once with the last snapshot, through the same schedule as every frame,
    /// so between changes no update is sent for them: the system draws the
    /// times and bars. An alert makes the update an alerting one, which opens
    /// the Island by itself; the schedule sends it at once and never drops
    /// it. Without a running activity there is no alert.
    ///
    /// The question's answer shows for a few seconds and goes again: both are
    /// moments of the presenter's clock, sent here like any countdown change,
    /// so this stays the only sender of updates.
    func updateCountdown(_ countdown: IslandCountdown?, longCooldown: LongCooldownDisplay?, alert: ActivityAlert?) {
        guard countdown != options.countdown || longCooldown != options.longCooldown || alert != nil else { return }
        options.countdown = countdown
        options.longCooldown = longCooldown
        guard activity != nil, let latest else { return }
        update(latest.snapshot, table: latest.table, alert: alert)
    }

    /// Changes Show on the Island's part of the options, and offers the last
    /// frame again when that changes whether the Island leaves the Glyphs
    /// out. Between hacks the content's key is unchanged and nothing is sent;
    /// in the middle of a hack the frame carries the countdown as the plan
    /// last released it, so nothing a countdown caused is pushed, and no
    /// alert.
    private func setOptions(_ change: (inout ActivityContentOptions) -> Void) {
        let hidGlyphs = options.hidesGlyphs
        change(&options)
        guard options.hidesGlyphs != hidGlyphs else { return }
        log("Show on the Island: Glyphs \(options.hidesGlyphs ? "left out" : "shown") "
            + "(\(options.islandDisplayMode.rawValue), window \(options.floatingWindowOpen ? "open" : "closed"))")
        guard activity != nil, let latest else { return }
        update(latest.snapshot, table: latest.table, alert: nil)
    }

    /// Shown on Apple Watch and in the Lock Screen's banner where there is
    /// no Island; the Island opens by itself and the sound plays.
    private func alertConfiguration(_ alert: ActivityAlert) -> AlertConfiguration {
        switch alert {
        case .shortCooldown(let secondsBefore):
            return reminderAlert(secondsBefore: secondsBefore)
        case .longCooldownQuestion(let kind):
            return questionAlert(kind: kind)
        }
    }

    /// A long cooldown's question as it first shows. Never sent again when
    /// the question comes back after a hack, and no alert at the cooldown's
    /// end: the reminder the player sets is the system's own.
    private func questionAlert(kind: CountdownKind) -> AlertConfiguration {
        switch kind {
        case .drone:
            return AlertConfiguration(
                title: LocalizedStringResource("Drone cooldown found",
                                               comment: "Title of the alert that opens the Dynamic Island with a long cooldown's question: the drone's move timer was read."),
                body: LocalizedStringResource("Remind you when the drone can move?",
                                              comment: "Body of the alert that opens the Dynamic Island with the drone cooldown's question; the buttons are on the Island and the Lock Screen."),
                sound: .default)
        case .burnout:
            return AlertConfiguration(
                title: LocalizedStringResource("Portal burnout found",
                                               comment: "Title of the alert that opens the Dynamic Island with a long cooldown's question: the game said a portal burned out and when it resets."),
                body: LocalizedStringResource("Remind you when the portal resets?",
                                              comment: "Body of the alert that opens the Dynamic Island with a burned-out portal's question; the buttons are on the Island and the Lock Screen."),
                sound: .default)
        case .portal:
            return AlertConfiguration(
                title: LocalizedStringResource("Long cooldown found",
                                               comment: "Title of the alert that opens the Dynamic Island with a long cooldown's question, for a cooldown with no name of its own."),
                body: LocalizedStringResource("Remind you when it ends?",
                                              comment: "Body of the alert that opens the Dynamic Island with a long cooldown's question; the buttons are on the Island and the Lock Screen."),
                sound: .default)
        }
    }

    /// The next hack reminder. A reminder held until its countdown ended is
    /// never sent (`CountdownDisplayPlan`), so there are always seconds left.
    private func reminderAlert(secondsBefore: Int) -> AlertConfiguration {
        AlertConfiguration(
            title: LocalizedStringResource("Portal cooldown ending",
                                           comment: "Title of the next hack reminder's alert, which opens the Dynamic Island shortly before a portal can be hacked again."),
            body: LocalizedStringResource("You can hack again in \(secondsBefore) seconds.",
                                          comment: "Body of the next hack reminder's alert. The placeholder is the lead the player chose, 3 to 15."),
            sound: .default)
    }

    /// Sends the pending state if it is due. While an update is still with the
    /// system this does nothing; its completion sends the newest state then.
    private func flush(at now: Double) {
        guard let activity, let update = schedule.take(at: now) else { return }
        flushTask?.cancel()
        flushTask = nil
        updatesSent += 1
        if update.key == lastSentKey { updatesRenewalOnly += 1 } else { updatesChangedKey += 1 }
        let compactKey = update.content.compactKey
        if compactKey != lastSentCompactKey { updatesChangedCompact += 1 }
        lastSentKey = update.key
        lastSentCompactKey = compactKey
        let staleDate = update.freshUntil.map { Date().addingTimeInterval($0 - now) }
        var sentAlert = update.alert
        // A question hidden again before its alert went out, as when a hack
        // began in between, must not alert for content without it.
        if case .longCooldownQuestion = sentAlert, update.content.longCooldown?.phase != .asking { sentAlert = nil }
        let alert = sentAlert.map(alertConfiguration)
        switch sentAlert {
        case .shortCooldown: log("next hack reminder alert")
        case .longCooldownQuestion: log("long cooldown question alert")
        case nil: break
        }
        let activityID = activity.id
        Task {
            await activity.update(ActivityContent(state: update.content, staleDate: staleDate),
                                  alertConfiguration: alert)
            await MainActor.run { self.updateFinished(activityID: activityID, sentAt: now) }
        }
    }

    private func updateFinished(activityID: String, sentAt: Double) {
        guard activity?.id == activityID else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lastUpdateMilliseconds = (now - sentAt) * 1000
        schedule.sendFinished()
        guard let delay = schedule.delayUntilDue(at: now) else { return }
        if delay > 0 { schedulePendingFlush(after: delay) } else { flush(at: now) }
    }

    /// Sends whatever the newest held state is once the throttle window has
    /// passed. One timer at a time; a newer state simply replaces the old one.
    private func schedulePendingFlush(after delay: Double) {
        guard flushTask == nil, let activityID = activity?.id else { return }
        flushTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0.01, delay))) }
            catch { return }
            guard !Task.isCancelled, let self, self.activity?.id == activityID else { return }
            self.flushTask = nil
            self.flush(at: ProcessInfo.processInfo.systemUptime)
        }
    }

    func stop() {
        guard let activity else { return }
        self.activity = nil
        isRunning = false
        schedule = ActivityUpdateSchedule()
        lastSentKey = nil
        lastSentCompactKey = nil
        latest = nil
        flushTask?.cancel()
        flushTask = nil
        status = "Live Activity off"
        log("ending")
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func log(_ message: String) {
        onEvent?("activity: \(message)")
    }
}
