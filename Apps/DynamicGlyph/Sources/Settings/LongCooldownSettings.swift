import SwiftUI
import GlyphRecognition

/// The Long cooldowns part of the Next hack reminder page: its own switch,
/// apart from the next hack reminder's, and what happens when one is found.
/// Off until the player turns it on; turning it on opens the guided setup
/// (`LongCooldownSetupView`), which asks for notification permission in the
/// foreground, where the prompt can show, and turns them on when finished.
///
/// The page presents the setup and refreshes the permissions
/// (`longCooldownSetup(_:engine:)`): a form hands a section's modifiers to
/// each of its rows, and a sheet presented by several rows at once closes
/// itself and opens again.
struct LongCooldownSettingsSection: View {
    @ObservedObject var engine: CaptureEngine
    /// Why the guided setup is open; the page presents it.
    @Binding var setup: LongCooldownSetupReason?

    @StateObject private var player = ReminderSoundPlayer()

    var body: some View {
        Section {
            Toggle("Long cooldown reminders", isOn: Binding(
                get: { engine.longCooldownRemindersEnabled },
                set: { on in
                    if on { setup = .turningOn } else { engine.longCooldownRemindersEnabled = false }
                }))
            if engine.longCooldownRemindersEnabled {
                Button("Set up reminders…") { setup = .changing }
                Picker("When found", selection: $engine.longCooldownMode) {
                    ForEach(LongCooldownMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if engine.longCooldownMode != .never {
                    if ReminderScheduler.alarmsAvailable {
                        Picker("Remind by", selection: $engine.longCooldownMethod) {
                            ForEach(ReminderMethod.allCases, id: \.self) { method in
                                Text(method.title).tag(method)
                            }
                        }
                    } else {
                        LabeledContent("Remind by") { Text(ReminderMethod.notification.title) }
                    }
                    let method = ReminderScheduler.alarmsAvailable ? engine.longCooldownMethod : .notification
                    Picker("Sound", selection: Binding(
                        get: { engine.longCooldownSound.resolved(for: method) },
                        set: { sound in
                            engine.longCooldownSound = sound
                            player.play(sound)
                        })) {
                        ForEach(ReminderSound.options(for: method), id: \.self) { sound in
                            Text(sound.title).tag(sound)
                        }
                    }
                    if method == .notification {
                        Toggle("Time Sensitive", isOn: $engine.longCooldownTimeSensitive)
                    }
                }
                Toggle("Show long cooldowns", isOn: $engine.showsLongCooldowns)
            }
        } header: {
            Text("Long cooldowns")
        } footer: {
            footer
        }
        .onDisappear { player.stop() }
    }

    @ViewBuilder
    private var footer: some View {
        if !engine.longCooldownRemindersEnabled {
            Text("A reminder when the drone can move again or a burned-out portal resets. Dynamic Glyph reads the time in the game.")
        } else if let warning {
            VStack(alignment: .leading, spacing: 6) {
                Text(warning).foregroundStyle(.orange)
                if engine.notificationPermission == .denied || engine.alarmPermission == .denied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Changes apply to reminders set from now on.")
                if engine.longCooldownTimeSensitive, engine.longCooldownMethod == .notification {
                    Text("Time Sensitive notifications can show during a Focus when iOS allows it.")
                }
            }
        }
    }

    /// What stops a reminder from being set, most serious first.
    private var warning: LocalizedStringKey? {
        guard engine.longCooldownMode != .never else { return nil }
        if let permission = LongCooldownPermissionWarning.text(method: engine.longCooldownMethod,
                                                               notifications: engine.notificationPermission,
                                                               alarms: engine.alarmPermission) {
            return permission
        }
        if engine.longCooldownMode == .ask, !engine.liveActivityEnabled || !engine.activity.areActivitiesEnabled {
            return "Ask needs the Dynamic Island. With it off, long cooldowns get no reminder."
        }
        return nil
    }
}

/// What the page holding `LongCooldownSettingsSection` does once for it:
/// presents the guided setup, keeps the permissions current, and asks for
/// the alarm permission the moment Alarm is picked.
private struct LongCooldownSetupPresenter: ViewModifier {
    @ObservedObject var engine: CaptureEngine
    @Binding var setup: LongCooldownSetupReason?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: engine.longCooldownMethod) { _, method in
                // Asked the moment the player picks it, in the foreground.
                if method == .alarm, engine.alarmPermission == .notAsked {
                    Task { await engine.requestAlarmPermission() }
                }
            }
            .task { await engine.refreshReminderPermissions() }
            .onChange(of: scenePhase) { _, phase in
                // Back from the Settings app, where the permissions are changed.
                if phase == .active { Task { await engine.refreshReminderPermissions() } }
            }
            .sheet(item: $setup) { reason in
                LongCooldownSetupView(engine: engine, turnsOn: reason == .turningOn)
            }
    }
}

extension View {
    /// Presents the long cooldown setup for `setup` from this view, which
    /// must be the whole page, not a row or a section of its form.
    func longCooldownSetup(_ setup: Binding<LongCooldownSetupReason?>, engine: CaptureEngine) -> some View {
        modifier(LongCooldownSetupPresenter(engine: engine, setup: setup))
    }
}

/// The reminders still to go off, and every group without one, missed,
/// declined or cancelled, open to a `Remind me`, on the same page. Shown
/// only when there are any, with the reminders turned on or not, so a
/// reminder can always be cancelled and any group turned back on. Home's
/// card (`LongCooldownRemindersCard`) shows fewer, with the same rows.
struct LongCooldownReminderList: View {
    @ObservedObject var engine: CaptureEngine

    private var rows: [LongCooldownCluster] {
        engine.longCooldownClusters.filter { $0.isScheduled || $0.hasNoReminder }
    }

    var body: some View {
        Group {
            if !rows.isEmpty || !engine.orphanReminders.isEmpty {
                Section("Reminders") {
                    ForEach(rows) { cluster in
                        LongCooldownReminderRow(engine: engine, cluster: cluster)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if cluster.isScheduled {
                                    CancelReminderSwipeButton { engine.cancelLongCooldownReminder(cluster.id) }
                                }
                            }
                    }
                    ForEach(engine.orphanReminders) { pending in
                        OrphanReminderRow(engine: engine, pending: pending)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                CancelReminderSwipeButton { engine.cancelOrphanReminder(pending) }
                            }
                    }
                }
            }
        }
        .task { await engine.reconcileLongCooldownReminders() }
    }
}

/// One group in a reminder list, on Home or in Settings: what cools down
/// and when, how it reminds, the time left and a bar draining to its end.
/// A scheduled reminder is cancelled from the row's context menu, its
/// VoiceOver action, or the list's swipe; a group without one offers
/// `Remind me`.
struct LongCooldownReminderRow: View {
    @ObservedObject var engine: CaptureEngine
    let cluster: LongCooldownCluster

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: cluster.kind.symbolName)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cluster.title)
                    HStack(spacing: 4) {
                        if case .scheduled(let method, _) = cluster.status {
                            Label {
                                Text(method.title)
                            } icon: {
                                Image(systemName: method.symbolName)
                            }
                        } else {
                            Text("No reminder")
                            Text(verbatim: "·").accessibilityHidden(true)
                            ReminderTimeLeft(end: cluster.firstEnd)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if cluster.isScheduled {
                    ReminderTimeLeft(end: cluster.firstEnd)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Remind me") { Task { await engine.remindLongCooldown(cluster.id) } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            ReminderBar(end: cluster.firstEnd, scale: cluster.rulerSeconds, isScheduled: cluster.isScheduled)
        }
        .cancelsReminder(cluster.isScheduled ? { engine.cancelLongCooldownReminder(cluster.id) } : nil)
    }
}

/// A reminder the system holds that no group lists, as after a reinstall of
/// the app's data: when it goes off and the time left, cancelled as a
/// group's reminder is.
struct OrphanReminderRow: View {
    @ObservedObject var engine: CaptureEngine
    let pending: ReminderScheduler.Pending

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: pending.method.symbolName)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if let fire = pending.fire {
                        Text("Reminder at \(fire, format: .dateTime.hour().minute())")
                    } else {
                        Text("Reminder")
                    }
                    Text(pending.method.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let fire = pending.fire {
                    ReminderTimeLeft(end: fire)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if let fire = pending.fire {
                ReminderBar(end: fire, scale: ReminderRuler.seconds(timeLeft: fire.timeIntervalSinceNow),
                            isScheduled: true)
            }
        }
        .cancelsReminder { engine.cancelOrphanReminder(pending) }
    }
}

/// The time left until `end`, counted down by the system itself, so the app
/// runs no timer for it; it stays at zero once `end` has passed.
struct ReminderTimeLeft: View {
    let end: Date

    var body: some View {
        let now = Date()
        Text(timerInterval: now...max(now, end), countsDown: true)
            .monospacedDigit()
    }
}

/// A slim bar draining to `end` on a fixed `scale` (`ReminderRuler`), drawn
/// by the system from the interval, so the app runs no timer for it. Hidden
/// from VoiceOver: the row already speaks the time left.
struct ReminderBar: View {
    let end: Date
    let scale: TimeInterval
    let isScheduled: Bool

    var body: some View {
        ProgressView(timerInterval: end.addingTimeInterval(-scale)...end, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(isScheduled ? Color.orange : Color.secondary)
        .accessibilityHidden(true)
    }
}

/// A list row's trailing swipe that cancels its reminder. Not the
/// destructive role: a cancelled group stays in Settings' list, and that
/// role would animate the row away.
struct CancelReminderSwipeButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Cancel reminder", systemImage: "bell.slash")
        }
        .tint(.red)
    }
}

extension View {
    /// The row's own ways to cancel its reminder, wherever it is listed: a
    /// context menu and a VoiceOver action. Nil leaves the row as it is.
    @ViewBuilder
    func cancelsReminder(_ cancel: (() -> Void)?) -> some View {
        if let cancel {
            accessibilityElement(children: .combine)
                .contextMenu {
                    Button(role: .destructive, action: cancel) {
                        Label("Cancel reminder", systemImage: "bell.slash")
                    }
                }
                .accessibilityAction(named: Text("Cancel reminder"), cancel)
        } else {
            self
        }
    }
}

extension LongCooldownMode {
    var title: LocalizedStringKey {
        switch self {
        case .always: "Always remind"
        case .ask: "Ask"
        case .never: "Never"
        }
    }
}

extension ReminderMethod {
    var title: LocalizedStringKey {
        switch self {
        case .notification: "Notification"
        case .alarm: "Alarm"
        }
    }
}

extension LongCooldownCluster {
    /// "Drone · 14:32", "Portal reset · 14:32", or for a group of burnouts
    /// "3 portals resetting · 14:00–14:04".
    var title: LocalizedStringKey {
        switch kind {
        case .burnout where count > 1:
            return "\(count) portals resetting · \(firstEnd, format: .dateTime.hour().minute())–\(lastEnd, format: .dateTime.hour().minute())"
        case .burnout: return "Portal reset · \(firstEnd, format: .dateTime.hour().minute())"
        case _ where count > 1:
            return "\(count) cooldowns · \(firstEnd, format: .dateTime.hour().minute())–\(lastEnd, format: .dateTime.hour().minute())"
        case .drone: return "Drone · \(firstEnd, format: .dateTime.hour().minute())"
        case .portal: return "Cooldown · \(firstEnd, format: .dateTime.hour().minute())"
        }
    }
}
