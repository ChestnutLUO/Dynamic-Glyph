import Foundation
import UserNotifications

/// The sound a long cooldown's reminder plays, by notification or alarm.
/// The bundled sounds are made by `scripts/make-reminder-sounds.py`. Of the
/// iPhone's own sounds iOS lets an app use only its notification or alarm
/// sound, and for a notification its ringtone; its other tones cannot be
/// chosen or played from here.
enum ReminderSound: String, CaseIterable, Sendable {
    /// The iPhone's own sound for the method: its notification sound, or
    /// its alarm sound.
    case standard
    /// The iPhone's ringtone. Notifications only: an alarm cannot play it.
    case ringtone
    case chime
    case pulse
    case bell

    /// The bundled file; nil for the iPhone's own sounds.
    var fileName: String? {
        switch self {
        case .standard, .ringtone: return nil
        case .chime, .pulse, .bell: return "reminder-\(rawValue).caf"
        }
    }

    /// The sounds a reminder by `method` can play, in the picker's order.
    static func options(for method: ReminderMethod) -> [ReminderSound] {
        method == .alarm ? allCases.filter { $0 != .ringtone } : allCases
    }

    /// What a reminder by `method` plays for this choice: the ringtone,
    /// which an alarm cannot play, falls back to the alarm sound.
    func resolved(for method: ReminderMethod) -> ReminderSound {
        Self.options(for: method).contains(self) ? self : .standard
    }

    var notificationSound: UNNotificationSound {
        switch self {
        case .standard: return .default
        case .ringtone: return .defaultRingtone
        case .chime, .pulse, .bell: return UNNotificationSound(named: UNNotificationSoundName(fileName ?? ""))
        }
    }
}
