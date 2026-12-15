import Foundation
import UserNotifications
#if canImport(AlarmKit)
import ActivityKit
import AlarmKit
#endif

/// Hands a long cooldown's reminder to the system the moment it is set: a
/// local notification, or an AlarmKit alarm from iOS 26. Either goes off at
/// the group's first end whatever the app does in between, Stop and closing
/// it included, so the app keeps no timer for it.
///
/// Permission is never asked here: Settings asks in the foreground, where
/// the prompt can show (it never showed over the game). Each reminder checks again what is allowed at that moment and
/// uses the chosen method, or the other one only if it is already allowed
/// (`ReminderMethod.order`).
@MainActor
final class ReminderScheduler: LongCooldownScheduling {
    /// The identifier every long-cooldown notification starts with, which
    /// `AppNotificationDelegate` shows while the app is in front, and whose
    /// tap opens the game as the alarm's Open Ingress does.
    static let notificationPrefix = "long-cooldown."

    var onEvent: ((String) -> Void)?
    private let preferences: AppPreferences
    private let center = UNUserNotificationCenter.current()

    init(preferences: AppPreferences = AppPreferences()) {
        self.preferences = preferences
    }

    /// Whether this iPhone can set alarms at all: iOS 26 and the SDK that
    /// has AlarmKit.
    static var alarmsAvailable: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    func schedule(_ cluster: LongCooldownCluster) async -> LongCooldownScheduleResult {
        let order = ReminderMethod.order(preferred: preferences.longCooldownMethod,
                                         allowed: await allowedMethods())
        guard !order.isEmpty else { return .notSet(.notAllowed) }
        for method in order {
            do {
                let requestID: String
                switch method {
                case .notification: requestID = try await addNotification(for: cluster)
                case .alarm: requestID = try await addAlarm(for: cluster)
                }
                return .scheduled(method: method, requestID: requestID)
            } catch {
                onEvent?("long cooldown \(method.rawValue) refused: \(error.localizedDescription)")
            }
        }
        return .notSet(.failed)
    }

    /// Takes a scheduled reminder back.
    func cancel(method: ReminderMethod, requestID: String) {
        switch method {
        case .notification:
            center.removePendingNotificationRequests(withIdentifiers: [requestID])
        case .alarm:
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *), let id = UUID(uuidString: requestID) {
                do { try AlarmManager.shared.cancel(id: id) } catch {
                    onEvent?("long cooldown alarm cancel failed: \(error.localizedDescription)")
                }
            }
            #endif
        }
    }

    /// A long-cooldown reminder the system holds.
    struct Pending: Equatable, Identifiable {
        let method: ReminderMethod
        let requestID: String
        let fire: Date?
        var id: String { requestID }
    }

    /// Every long-cooldown reminder still to go off.
    func pending() async -> [Pending] {
        var found = await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(Self.notificationPrefix) }
            .map { request in
                Pending(method: .notification, requestID: request.identifier,
                        fire: (request.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate())
            }
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let alarms = try AlarmManager.shared.alarms
                let now = Date()
                for alarm in alarms {
                    guard let fire = Self.state(of: alarm).pendingFire(at: now) else { continue }
                    found.append(Pending(method: .alarm, requestID: alarm.id.uuidString, fire: fire))
                }
            } catch {
                onEvent?("long cooldown alarms unreadable: \(error.localizedDescription)")
            }
        }
        #endif
        return found.sorted { ($0.fire ?? .distantFuture) < ($1.fire ?? .distantFuture) }
    }

    /// Take the snapshot synchronously on entry. A later alarm must keep
    /// ringing even if the player leaves the app open on the reminder list.
    func stopAlertsOnOpen() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let alarms = try AlarmManager.shared.alarms
                let states = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, Self.state(of: $0)) })
                let alerts = Self.visibleAlerts
                let visible = Set(alerts.map { $0.content.state.alarmID })
                let ids = ReminderAlarmPolicy.alertsToEnd(onOpen: states, visible: visible)
                for id in ids where states[id] == .alerting {
                    do { try AlarmManager.shared.stop(id: id) } catch {
                        onEvent?("long cooldown alarm stop failed: \(error.localizedDescription)")
                    }
                }
                for alert in alerts where ids.contains(alert.content.state.alarmID) {
                    Task { await alert.end(nil, dismissalPolicy: .immediate) }
                }
            } catch {
                onEvent?("long cooldown alarms unreadable: \(error.localizedDescription)")
            }
        }
        #endif
    }

    /// Either button acknowledges just its own alarm. AlarmKit may already
    /// have stopped it before delivering the intent.
    static func dismissAlarm(_ requestID: String) async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), let id = UUID(uuidString: requestID) {
            let alerts = visibleAlerts.filter { $0.content.state.alarmID == id }
            try? AlarmManager.shared.stop(id: id)
            for alert in alerts { await alert.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func state(of alarm: Alarm) -> ReminderAlarmPolicy.State {
        if alarm.state == .alerting { return .alerting }
        if alarm.state == .scheduled, case .fixed(let date)? = alarm.schedule { return .scheduled(date) }
        return .other
    }

    /// Only alerts ActivityKit still exposes. The capture's Live Activity
    /// has a different attributes type and must stay up.
    @available(iOS 26.0, *)
    private static var visibleAlerts: [Activity<AlarmAttributes<LongCooldownAlarmMetadata>>] {
        Activity<AlarmAttributes<LongCooldownAlarmMetadata>>.activities.filter {
            if case .alert = $0.content.state.mode { return true }
            return false
        }
    }
    #endif

    // MARK: - Permissions

    enum Permission: Equatable {
        case notAsked, allowed, denied
    }

    func notificationPermission() async -> Permission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        case .notDetermined: return .notAsked
        @unknown default: return .denied
        }
    }

    /// Asks once; later calls return what the player answered.
    func requestNotificationPermission() async -> Permission {
        guard await notificationPermission() == .notAsked else { return await notificationPermission() }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            onEvent?("notification permission request failed: \(error.localizedDescription)")
        }
        return await notificationPermission()
    }

    func alarmPermission() -> Permission {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .allowed
            case .denied: return .denied
            case .notDetermined: return .notAsked
            @unknown default: return .denied
            }
        }
        #endif
        return .denied
    }

    func requestAlarmPermission() async -> Permission {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), alarmPermission() == .notAsked {
            do {
                _ = try await AlarmManager.shared.requestAuthorization()
            } catch {
                onEvent?("alarm permission request failed: \(error.localizedDescription)")
            }
        }
        #endif
        return alarmPermission()
    }

    private func allowedMethods() async -> Set<ReminderMethod> {
        var allowed: Set<ReminderMethod> = []
        if await notificationPermission() == .allowed { allowed.insert(.notification) }
        if alarmPermission() == .allowed { allowed.insert(.alarm) }
        return allowed
    }

    // MARK: - Requests

    private func addNotification(for cluster: LongCooldownCluster) async throws -> String {
        let content = UNMutableNotificationContent()
        content.title = String(localized: Self.title(for: cluster))
        content.body = Self.body(for: cluster)
        content.sound = preferences.longCooldownSound.notificationSound
        content.interruptionLevel = preferences.longCooldownTimeSensitive ? .timeSensitive : .active
        let identifier = Self.notificationPrefix + cluster.id
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, cluster.firstEnd.timeIntervalSinceNow),
                                                        repeats: false)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return identifier
    }

    private func addAlarm(for cluster: LongCooldownCluster) async throws -> String {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let id = UUID()
            let configuration = AlarmManager.AlarmConfiguration<LongCooldownAlarmMetadata>.alarm(
                schedule: .fixed(cluster.firstEnd), attributes: Self.alarmAttributes(for: cluster),
                stopIntent: StopReminderAlarmIntent(alarmID: id.uuidString),
                secondaryIntent: OpenIngressFromReminderIntent(alarmID: id.uuidString),
                sound: Self.alarmSound(preferences.longCooldownSound))
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
            return id.uuidString
        }
        #endif
        throw ReminderSchedulerError.alarmsUnavailable
    }

    #if canImport(AlarmKit)
    /// The alarm's sound: a bundled file, or the iPhone's alarm sound, which
    /// also stands in for the ringtone an alarm cannot play.
    @available(iOS 26.0, *)
    private static func alarmSound(_ sound: ReminderSound) -> AlertConfiguration.AlertSound {
        sound.resolved(for: .alarm).fileName.map { .named($0) } ?? .default
    }

    /// An alert only, with no countdown on the Lock Screen: the capture's
    /// Live Activity already counts while it runs. Its second button opens
    /// the game, asking for screen sharing first when capture isn't running
    /// (`OpenIngressFromReminderIntent`). The stop button is the system's
    /// own from iOS 26.1; iOS 26.0 still needs one passed.
    @available(iOS 26.0, *)
    private static func alarmAttributes(for cluster: LongCooldownCluster) -> AlarmAttributes<LongCooldownAlarmMetadata> {
        let title = Self.title(for: cluster)
        // Home's Open Ingress button's words, so the catalog has one entry.
        let openIngress = AlarmButton(text: LocalizedStringResource("Open Ingress"), textColor: .white,
                                      systemImageName: "arrow.up.forward.app")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: openIngress, secondaryButtonBehavior: .custom)
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(text: LocalizedStringResource("Done",
                                                                      comment: "Button that stops a long cooldown's alarm, on iOS 26.0."),
                                        textColor: .white, systemImageName: "checkmark"),
                secondaryButton: openIngress, secondaryButtonBehavior: .custom)
        }
        return AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: LongCooldownAlarmMetadata(),
                               tintColor: cluster.kind == .burnout ? LongCooldownDisplay.burnoutTint : .orange)
    }
    #endif

    /// What the reminder says when it goes off.
    static func title(for cluster: LongCooldownCluster) -> LocalizedStringResource {
        switch cluster.kind {
        case .burnout where cluster.count > 1:
            return LocalizedStringResource("\(cluster.count) portals can be hacked again",
                                           comment: "Reminder for several burned-out portals that the game has reset, on the Dynamic Island and Lock Screen while capture runs, and as the alarm's or notification's title. The placeholder is how many.")
        case .burnout:
            return LocalizedStringResource("The portal can be hacked again",
                                           comment: "Reminder when a burned-out portal has been reset by the game, on the Dynamic Island and Lock Screen while capture runs, and as the alarm's or notification's title.")
        case _ where cluster.count > 1:
            return LocalizedStringResource("\(cluster.count) cooldowns have ended",
                                           comment: "Title of a long-cooldown reminder for several cooldowns that shared one reminder. The placeholder is how many.")
        case .drone:
            return LocalizedStringResource("Your drone can move again",
                                           comment: "Title of the long-cooldown reminder when the drone's move timer has run out.")
        case .portal:
            return LocalizedStringResource("Your cooldown has ended",
                                           comment: "Title of a long-cooldown reminder for a cooldown with no name of its own.")
        }
    }

    static func body(for cluster: LongCooldownCluster) -> String {
        String(localized: "Dynamic Glyph read this cooldown in Ingress.",
               comment: "Body of a long-cooldown reminder: where the time came from.")
    }
}

enum ReminderSchedulerError: Error {
    case alarmsUnavailable
}

#if canImport(AlarmKit)
/// Nothing beyond the alarm's own presentation.
@available(iOS 26.0, *)
struct LongCooldownAlarmMetadata: AlarmMetadata {}
#endif
