import AVFoundation
import SwiftUI
import UIKit
import GlyphRecognition

/// Why the guided setup is open: to turn the reminders on, or to change how
/// they go off.
enum LongCooldownSetupReason: String, Identifiable {
    case turningOn, changing
    var id: String { rawValue }
}

/// The guided setup for long-cooldown reminders: Alarm or Notification, each
/// shown as it will look, the reminder's sound, and what iOS allows.
/// Opened as the reminders are turned on, from `Set up reminders…`, and from
/// first-run setup.
///
/// The choices take effect on `Turn on` or `Done`; `Cancel` leaves the
/// settings as they were. Permissions are asked the moment they are needed:
/// notifications as the setup opens to turn reminders on, alarms as Alarm is
/// chosen. Neither can be taken back by `Cancel`.
struct LongCooldownSetupView: View {
    @ObservedObject var engine: CaptureEngine
    /// Turning the reminders on: the last button turns them on, and
    /// notification permission is asked as the setup opens.
    let turnsOn: Bool
    /// Whether the setup was finished with its button and the reminders are
    /// on: false for `Cancel`, whatever was on before.
    var onFinish: ((Bool) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var method: ReminderMethod
    @State private var sound: ReminderSound
    @StateObject private var player = ReminderSoundPlayer()

    init(engine: CaptureEngine, turnsOn: Bool, onFinish: ((Bool) -> Void)? = nil) {
        self.engine = engine
        self.turnsOn = turnsOn
        self.onFinish = onFinish
        _method = State(initialValue: ReminderScheduler.alarmsAvailable ? engine.longCooldownMethod : .notification)
        _sound = State(initialValue: engine.longCooldownSound)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    VStack(spacing: 12) {
                        if ReminderScheduler.alarmsAvailable { methodCard(.alarm) }
                        methodCard(.notification)
                    }
                    soundPicker
                    permissions
                    Text(turnsOn
                         ? LocalizedStringResource("You can change this later in Settings.")
                         : LocalizedStringResource("Changes apply to reminders set from now on."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) { finishButton }
            .navigationTitle(Text("Long cooldown reminders"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { close(applying: false) }
                }
            }
        }
        .interactiveDismissDisabled()
        .task {
            await engine.refreshReminderPermissions()
            if turnsOn, engine.notificationPermission == .notAsked {
                await engine.requestNotificationPermission()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the Settings app, where the permissions are changed.
            if phase == .active { Task { await engine.refreshReminderPermissions() } }
        }
        .onDisappear { player.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "alarm").font(.largeTitle).foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Remind you when a long cooldown ends?").font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text("Dynamic Glyph reads the drone's cooldown and a burned-out portal's reset in Ingress. When one is long, a reminder can go off the moment it ends, even after you stop sharing your screen.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Method

    private func methodCard(_ option: ReminderMethod) -> some View {
        let selected = method == option
        // At accessibility sizes the preview goes above the words.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return Button {
            choose(option)
        } label: {
            layout {
                ReminderMethodPreview(method: option)
                    .frame(width: 104, height: 140)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Label {
                            Text(option.title)
                        } icon: {
                            Image(systemName: option.symbolName)
                        }
                        .font(.headline)
                        Spacer(minLength: 8)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            .font(.title3)
                            .accessibilityHidden(true)
                    }
                    Text(option.explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choose(_ option: ReminderMethod) {
        method = option
        if option == .alarm, engine.alarmPermission == .notAsked {
            Task { await engine.requestAlarmPermission() }
        }
    }

    // MARK: - Sound

    private var soundPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sound").font(.headline)
            VStack(spacing: 0) {
                let options = ReminderSound.options(for: method)
                let chosen = sound.resolved(for: method)
                ForEach(options, id: \.self) { option in
                    Button {
                        sound = option
                        player.play(option)
                    } label: {
                        HStack {
                            Text(option.title)
                            Spacer()
                            if player.playing == option {
                                Image(systemName: "speaker.wave.2.fill")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            if chosen == option {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen == option ? .isSelected : [])
                    if option != options.last { Divider().padding(.leading) }
                }
            }
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(ReminderSound.pickerNote(for: method))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Permissions

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            permissionRow(Text("Notifications"), engine.notificationPermission) {
                await engine.requestNotificationPermission()
            }
            if ReminderScheduler.alarmsAvailable {
                permissionRow(Text("Alarms"), engine.alarmPermission) {
                    await engine.requestAlarmPermission()
                }
            }
            if let warning = LongCooldownPermissionWarning.text(method: method,
                                                                 notifications: engine.notificationPermission,
                                                                 alarms: engine.alarmPermission) {
                Text(warning).font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.bordered)
            }
        }
        .card()
    }

    private func permissionRow(_ name: Text, _ permission: ReminderScheduler.Permission,
                               ask: @escaping () async -> Void) -> some View {
        HStack {
            name
            Spacer()
            switch permission {
            case .allowed:
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .denied:
                Label("Not allowed", systemImage: "xmark.circle.fill").foregroundStyle(.orange)
            case .notAsked:
                Button("Allow") { Task { await ask() } }
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Finishing

    private var finishButton: some View {
        Button {
            close(applying: true)
        } label: {
            Text(turnsOn ? LocalizedStringResource("Turn on") : LocalizedStringResource("Done"))
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding()
        .background(.bar)
    }

    private func close(applying: Bool) {
        player.stop()
        if applying {
            engine.longCooldownMethod = method
            // What the picker showed: a ringtone left from Notification is
            // the alarm sound under Alarm.
            engine.longCooldownSound = sound.resolved(for: method)
            if turnsOn { engine.longCooldownRemindersEnabled = true }
        }
        onFinish?(applying && engine.longCooldownRemindersEnabled)
        dismiss()
    }
}

/// What stops a reminder by `method` from going off as chosen, from what iOS
/// allows; nil when nothing does. Shared by Settings and the guided setup.
@MainActor
enum LongCooldownPermissionWarning {
    static func text(method: ReminderMethod, notifications: ReminderScheduler.Permission,
                     alarms: ReminderScheduler.Permission) -> LocalizedStringKey? {
        let chosen = ReminderScheduler.alarmsAvailable ? method : .notification
        switch (chosen, notifications, alarms) {
        case (.notification, .denied, .allowed):
            return "Notifications are off for Dynamic Glyph in the Settings app, so reminders use alarms."
        case (.notification, .denied, _):
            return "Notifications are off for Dynamic Glyph in the Settings app, so no reminder can be set."
        case (.alarm, .allowed, .denied):
            return "Alarms are off for Dynamic Glyph in the Settings app, so reminders use notifications."
        case (.alarm, _, .denied):
            return "Alarms and notifications are off for Dynamic Glyph in the Settings app, so no reminder can be set."
        default:
            return nil
        }
    }
}

extension ReminderMethod {
    /// What the method does, in the guided setup.
    var explanation: LocalizedStringKey {
        switch self {
        case .alarm:
            return "Rings even in Silent mode or during a Focus. Tap the stop button or open Dynamic Glyph to silence it. Swiping it away can leave the Dynamic Island blank."
        case .notification:
            return "A notification with a sound, like a message. Silent mode and Focus can keep it quiet."
        }
    }
}

extension ReminderSound {
    var title: LocalizedStringKey {
        switch self {
        case .standard: return "Default"
        case .ringtone: return "Ringtone"
        case .chime: return "Chime"
        case .pulse: return "Pulse"
        case .bell: return "Bell"
        }
    }

    /// Under the picker: what the iPhone's own sounds are, which cannot be
    /// played from here, and that the others can.
    static func pickerNote(for method: ReminderMethod) -> LocalizedStringKey {
        switch method {
        case .alarm:
            return "Default is the iPhone's alarm sound. Tap the others to hear them. An alarm repeats its sound until you stop it."
        case .notification:
            return "Default is the iPhone's notification sound and Ringtone its ringtone. Tap the others to hear them."
        }
    }
}

/// Plays a bundled reminder sound once, for the sound picker.
@MainActor
final class ReminderSoundPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: ReminderSound?
    private var player: AVAudioPlayer?
    /// The preview claimed the session and has not handed it back.
    private var ownsSession = false

    /// Plays `sound`, stopping any other; the iPhone's own sounds cannot be
    /// played from here, so they only stop it.
    func play(_ sound: ReminderSound) {
        stopPlayer()
        guard let name = sound.fileName, let url = Bundle.main.url(forResource: name, withExtension: nil) else {
            releaseSession()
            return
        }
        let session = AVAudioSession.sharedInstance()
        if !ownsSession, ReminderPreviewAudio.claimsSession(category: session.category, options: session.categoryOptions) {
            do {
                try session.setCategory(.playback, mode: .default, options: [.duckOthers])
                try session.setActive(true)
                ownsSession = true
            } catch {
                // Without it the preview would follow the Silent switch, or
                // stop the player's music: skip it.
                releaseSession()
                return
            }
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.play()
            self.player = player
            playing = sound
        } catch {
            // Only the preview is lost; the reminder plays the file itself.
            releaseSession()
        }
    }

    func stop() {
        stopPlayer()
        releaseSession()
    }

    private func stopPlayer() {
        player?.stop()
        player = nil
        playing = nil
    }

    /// Hands the session back, so other audio comes back to full volume.
    private func releaseSession() {
        guard ownsSession else { return }
        ownsSession = false
        let session = AVAudioSession.sharedInstance()
        guard ReminderPreviewAudio.releasesSession(category: session.category, mode: session.mode) else { return }
        // A failure leaves other audio ducked until this app's session ends;
        // the next preview or the floating window sets the session again.
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            guard let current = self.player, ObjectIdentifier(current) == finished else { return }
            self.stopPlayer()
            self.releaseSession()
        }
    }
}

/// A small Lock Screen showing the reminder as it will arrive: a notification
/// sliding in, or an alarm filling the screen with its Stop button, in a
/// four-second loop; with Reduce Motion on it stays still, shown. Drawn for
/// the eye only: the card's words say the same to VoiceOver.
private struct ReminderMethodPreview: View {
    let method: ReminderMethod
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let step = Int((context.date.timeIntervalSinceReferenceDate * 2).rounded(.down))
            let shown = reduceMotion || step % 8 >= 2
            screen(shown: shown, ringing: !reduceMotion && step.isMultiple(of: 2))
                .animation(reduceMotion ? nil : .spring(duration: 0.45), value: shown)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: step)
        }
        .accessibilityHidden(true)
    }

    private func screen(shown: Bool, ringing: Bool) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.32), .black],
                                     startPoint: .top, endPoint: .bottom))
            Text(verbatim: "9:41")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 14)
            switch method {
            case .notification: banner(shown: shown)
            case .alarm: alarm(shown: shown, ringing: ringing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var title: Text {
        Text("Your drone can move again")
    }

    private func banner(shown: Bool) -> some View {
        HStack(alignment: .top, spacing: 5) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.accentColor)
                .frame(width: 14, height: 14)
                .overlay(Image(systemName: "hexagon").font(.system(size: 8, weight: .bold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 1) {
                title.font(.system(size: 8, weight: .semibold)).lineLimit(2)
                Text("Dynamic Glyph").font(.system(size: 7)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(6)
        .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 6)
        .padding(.top, shown ? 46 : -40)
        .opacity(shown ? 1 : 0)
    }

    private func alarm(shown: Bool, ringing: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "alarm.fill")
                .font(.system(size: 22))
                .foregroundStyle(.orange)
                .rotationEffect(.degrees(shown ? (ringing ? 12 : -12) : 0))
            title.font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                .multilineTextAlignment(.center).lineLimit(2)
            Text("Stop")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 5)
                .background(.orange, in: Capsule())
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.55))
        .scaleEffect(shown ? 1 : 0.9)
        .opacity(shown ? 1 : 0)
    }
}
