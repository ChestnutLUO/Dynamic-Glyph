import Foundation
import GlyphRecognition
import SwiftUI

/// How a long cooldown's reminder reaches the player once it is set. Both
/// are handed to the system the moment the reminder is set, so they go off
/// after Stop and after the app is closed.
enum ReminderMethod: String, Codable, Hashable, CaseIterable, Sendable {
    /// A local notification.
    case notification
    /// An AlarmKit alarm, from iOS 26.
    case alarm

    /// The symbol the Island, the window and the reminder list draw for it.
    var symbolName: String {
        switch self {
        case .notification: return "bell.fill"
        case .alarm: return "alarm.fill"
        }
    }
}

/// What the Live Activity shows of a long cooldown's reminder: the question,
/// for a few seconds the answer to it, and for a few seconds the reminder's
/// moment. Built by `LongCooldownPrompt`; the widget only draws it.
///
/// A drone timer is one cooldown. Burnouts that end within five minutes of
/// the first of them share one reminder, so the question and the answer
/// carry how many there are and the span of their ends.
struct LongCooldownDisplay: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Hashable, Sendable {
        /// "Remind me?", with `Remind me` and `No`.
        case asking
        /// The reminder was handed to the system: the time and the method.
        case set
        /// Nothing was scheduled, and why.
        case notSet
        /// The reminder's moment came while capture runs. Shown with no
        /// alert of its own: the system's reminder is the one alert.
        case done
    }

    enum NotSetReason: String, Codable, Hashable, Sendable {
        /// Neither the chosen method nor its fallback is allowed in iOS
        /// Settings.
        case notAllowed
        /// The system refused the request.
        case failed
    }

    var phase: Phase
    /// The group's identity, which the buttons send back
    /// (`AnswerLongCooldownIntent`).
    var clusterID: String
    var kind: CountdownKind
    /// How many cooldowns share the reminder.
    var count: Int
    /// When the reminder goes off: the first cooldown's end.
    var firstEnd: Date
    /// The last cooldown's end, for the span of a group.
    var lastEnd: Date
    /// The method used, once set.
    var method: ReminderMethod? = nil
    var reason: NotSetReason? = nil

    /// A burnout's own colour, on the Island, the Lock Screen and its alarm,
    /// so it is never taken for the drone's: the red of a portal burned out,
    /// apart from the orange of a question and of the drone's alarm.
    static let burnoutTint = Color(red: 1.00, green: 0.33, blue: 0.27)

    /// What the Island draws differently, for the content's keys.
    var renderKey: String {
        func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate * 1000).rounded()) }
        return "\(phase.rawValue):\(clusterID):\(kind.rawValue):\(count):\(milliseconds(firstEnd))-"
            + "\(milliseconds(lastEnd)):\(method?.rawValue ?? "-"):\(reason?.rawValue ?? "-")"
    }
}
