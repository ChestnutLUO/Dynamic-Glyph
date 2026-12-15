import Foundation
import GlyphRecognition

/// When the next hack reminder alerts: once for each portal countdown, `lead`
/// seconds before it ends. Bookkeeping only; the alert is an alerting Live
/// Activity update, which `CountdownDisplayPlan` sends with the content of
/// that moment.
///
/// - Once per countdown: a reminder whose time has come has had its turn, and
///   its countdown never gets another, whatever the lead becomes.
/// - Never for the drone: the game sends its own push when the drone can move.
/// - Never at or after the end, and not when no more than the lead is left
///   when the countdown is first known: the player has just read the
///   cooldown on the game's screen.
/// - Portal countdowns that end within `IslandCountdown.readySeconds` of the
///   first of them share its reminder, as they share its Ready.
/// - Withdrawn when its countdown is dropped or the setting goes off.
struct CountdownReminderPlan {
    struct Reminder: Equatable {
        let countdownID: String
        let fire: Date
        /// The lead it was planned with, which the alert's text states.
        let secondsBefore: Int
    }

    /// The reminders still to come, by countdown identity.
    private(set) var pending: [String: Reminder] = [:]
    /// Countdowns whose reminder has had its turn.
    private var delivered: Set<String> = []

    /// When the next reminder is due.
    var nextFire: Date? { pending.values.map(\.fire).min() }

    /// Brings the reminders in line with `countdowns` at `now`, and returns
    /// the ones due now, earliest first, for an alert. `lead` nil means the
    /// setting is off and none is planned.
    mutating func update(_ countdowns: [PlacedCountdown], lead: Int?, at now: Date) -> [Reminder] {
        let running = Dictionary(countdowns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var due: [Reminder] = []
        for reminder in pending.values.sorted(by: { $0.fire < $1.fire }) where reminder.fire <= now {
            delivered.insert(reminder.countdownID)
            pending[reminder.countdownID] = nil
            // Late, as after a suspension, it still alerts if the countdown
            // has not ended.
            if lead != nil, let countdown = running[reminder.countdownID], countdown.end > now {
                due.append(reminder)
            }
        }
        delivered.formIntersection(running.keys)
        var wanted: [String: Reminder] = [:]
        if let lead, lead > 0 {
            // The end of the latest countdown, in order of ending, that has
            // or had a reminder of its own.
            var reminded: Date?
            for countdown in countdowns.filter({ $0.kind == .portal }).sorted(by: { $0.end < $1.end }) {
                if delivered.contains(countdown.id) {
                    reminded = countdown.end
                    continue
                }
                if let reminded, countdown.end.timeIntervalSince(reminded) <= IslandCountdown.readySeconds { continue }
                let fire = countdown.end.addingTimeInterval(-Double(lead))
                guard fire > now else { continue }
                wanted[countdown.id] = Reminder(countdownID: countdown.id, fire: fire, secondsBefore: lead)
                reminded = countdown.end
            }
        }
        pending = wanted
        return due
    }

    /// Forgets everything: capture started or stopped.
    mutating func removeAll() {
        pending = [:]
        delivered = []
    }
}
