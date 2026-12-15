import Foundation
import GlyphRecognition

/// The player's choice under "When found": what happens when a long
/// cooldown is first read.
enum LongCooldownMode: String, CaseIterable, Sendable {
    /// Schedule the reminder at once.
    case always
    /// Ask on the Dynamic Island; without one it counts as `never`.
    case ask
    /// Nothing.
    case never
}

/// Long cooldowns that share one reminder, and what became of it.
///
/// A group is anchored on its first end and takes any later cooldown of the
/// same kind that ends within `LongCooldownClusters.mergeWindow` of it. The
/// window never moves, so groups never chain, and a cooldown that joins
/// changes neither the reminder's time nor its request with the system.
struct LongCooldownCluster: Codable, Equatable, Identifiable, Sendable {
    enum Status: Codable, Equatable, Sendable {
        /// Its question is open, or waits behind another.
        case asking
        /// Handed to the scheduler, whose answer has not come back.
        case scheduling
        /// Scheduled with the system by `method`, under `requestID`.
        case scheduled(method: ReminderMethod, requestID: String)
        /// No reminder, missed rather than refused: the question timed out
        /// or was ended by Stop, a change of setting or the Island going
        /// away, or scheduling failed. Home and the reminder list offer
        /// `Remind me` until the first end. Saved groups from before
        /// `declined` and `cancelled` existed decode as this.
        case notReminded
        /// The player answered No. Only the reminder list offers
        /// `Remind me`.
        case declined
        /// The player cancelled the reminder, or it went from the system
        /// before the group ended. Only the reminder list offers
        /// `Remind me`.
        case cancelled
    }

    let kind: CountdownKind
    let firstEnd: Date
    /// Every cooldown's end, earliest first; the first is `firstEnd`.
    private(set) var ends: [Date]
    var status: Status

    init(kind: CountdownKind, end: Date, status: Status) {
        self.kind = kind
        firstEnd = end
        ends = [end]
        self.status = status
    }

    /// Kind and first end to the millisecond: unique, since two cooldowns of
    /// a kind that end that close are one cooldown read twice.
    var id: String { "\(kind.rawValue)-\(Int((firstEnd.timeIntervalSince1970 * 1000).rounded()))" }
    var count: Int { ends.count }
    var lastEnd: Date { ends.last ?? firstEnd }

    var isScheduled: Bool {
        if case .scheduled = status { return true }
        return false
    }

    /// No reminder, whether missed, declined or cancelled: the reminder
    /// list offers `Remind me`.
    var hasNoReminder: Bool {
        switch status {
        case .notReminded, .declined, .cancelled: return true
        case .asking, .scheduling, .scheduled: return false
        }
    }

    /// On Home's card: a reminder still to go off, or one missed. Groups
    /// the player declined or cancelled stay in the reminder list only.
    var isShownOnHome: Bool {
        isScheduled || status == .notReminded
    }

    /// The full length of this group's bar in a reminder list.
    var rulerSeconds: TimeInterval { ReminderRuler.seconds(for: kind) }

    /// This group's question, or the answer to it, as the Island draws it.
    func display(_ phase: LongCooldownDisplay.Phase, reason: LongCooldownDisplay.NotSetReason? = nil)
        -> LongCooldownDisplay {
        var method: ReminderMethod?
        if case .scheduled(let used, _) = status { method = used }
        return LongCooldownDisplay(phase: phase, clusterID: id, kind: kind, count: count, firstEnd: firstEnd,
                                   lastEnd: lastEnd, method: method, reason: reason)
    }

    fileprivate func holds(_ end: Date) -> Bool {
        ends.contains { abs($0.timeIntervalSince(end)) <= LongCooldownClusters.sameCooldownTolerance }
    }

    fileprivate func takes(_ kind: CountdownKind, end: Date) -> Bool {
        kind == self.kind && end >= firstEnd && end.timeIntervalSince(firstEnd) <= LongCooldownClusters.mergeWindow
    }

    fileprivate mutating func add(_ end: Date) {
        ends.append(end)
        ends.sort()
    }
}

/// The fixed scale of a reminder row's bar, as the displays draw theirs, so
/// the same time left fills the same share: an hour for the drone, four
/// hours for a burnout, the longest a portal stays burned out, five minutes
/// for anything shorter, and four hours for a reminder further off than an
/// hour.
enum ReminderRuler {
    static let hour: TimeInterval = 3600
    static let fourHours: TimeInterval = 14_400

    static func seconds(for kind: CountdownKind) -> TimeInterval {
        switch kind {
        case .portal: return TimeInterval(CountdownScale.seconds)
        case .drone: return hour
        case .burnout: return fourHours
        }
    }

    /// For a reminder known only by when it goes off, such as one the system
    /// holds that no group lists.
    static func seconds(timeLeft: TimeInterval) -> TimeInterval {
        timeLeft <= hour ? hour : fourHours
    }
}

/// The groups of long cooldowns still to end, saved between launches so the
/// reminder list can show and cancel what was scheduled.
struct LongCooldownClusters: Codable, Equatable, Sendable {
    /// A later cooldown of the same kind that ends within this of a group's
    /// first end shares its reminder.
    static let mergeWindow: TimeInterval = 300
    /// The same cooldown read again, as after capture starts over: the drone
    /// timer's reads agree within 1.5 s (`HackCountdownTracker`), and placing
    /// a reading on the wall clock adds a few milliseconds.
    static let sameCooldownTolerance: TimeInterval = 2

    enum Placement: Equatable {
        /// Already in a group: nothing changes.
        case known
        /// Joined the group with this identity.
        case joined(String)
        /// Started a group of its own.
        case started(LongCooldownCluster)
    }

    private(set) var all: [LongCooldownCluster] = []

    init(_ clusters: [LongCooldownCluster] = []) {
        all = clusters.sorted { $0.firstEnd < $1.firstEnd }
    }

    subscript(id: String) -> LongCooldownCluster? {
        all.first { $0.id == id }
    }

    /// Puts a cooldown of `kind` ending at `end` into the group that takes
    /// it, or into a new one with `status`.
    mutating func place(_ kind: CountdownKind, end: Date, newStatus status: LongCooldownCluster.Status) -> Placement {
        if all.contains(where: { $0.kind == kind && $0.holds(end) }) { return .known }
        if let index = all.firstIndex(where: { $0.takes(kind, end: end) }) {
            all[index].add(end)
            return .joined(all[index].id)
        }
        let cluster = LongCooldownCluster(kind: kind, end: end, status: status)
        all.append(cluster)
        all.sort { $0.firstEnd < $1.firstEnd }
        return .started(cluster)
    }

    mutating func setStatus(_ status: LongCooldownCluster.Status, of id: String) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].status = status
    }

    /// Drops the groups whose reminder time has come; returns their identities.
    @discardableResult
    mutating func dropEnded(at now: Date) -> [String] {
        let ended = all.filter { $0.firstEnd <= now }.map(\.id)
        all.removeAll { $0.firstEnd <= now }
        return ended
    }

    /// After a launch, nothing is asking or being scheduled any more: such a
    /// group lost its question or its answer with the app that held it.
    func restored(at now: Date) -> LongCooldownClusters {
        var restored = self
        restored.dropEnded(at: now)
        for index in restored.all.indices {
            switch restored.all[index].status {
            case .asking, .scheduling: restored.all[index].status = .notReminded
            case .scheduled, .notReminded, .declined, .cancelled: break
            }
        }
        return restored
    }
}

extension ReminderMethod {
    /// The methods to try for a reminder, in order: the chosen one if it is
    /// allowed, then the other only if it is already allowed. Never one the
    /// player has not allowed, so nothing ever asks for a permission behind
    /// their back; empty when neither is allowed.
    static func order(preferred: ReminderMethod, allowed: Set<ReminderMethod>) -> [ReminderMethod] {
        let order: [ReminderMethod] = preferred == .alarm ? [.alarm, .notification] : [.notification, .alarm]
        return order.filter(allowed.contains)
    }
}

/// What scheduling a group's reminder came to.
enum LongCooldownScheduleResult: Equatable, Sendable {
    case scheduled(method: ReminderMethod, requestID: String)
    case notSet(LongCooldownDisplay.NotSetReason)
}

/// Hands a group's reminder to the system: a notification or an alarm, by
/// the player's choice and the authorised-only fallback.
@MainActor
protocol LongCooldownScheduling: AnyObject {
    func schedule(_ cluster: LongCooldownCluster) async -> LongCooldownScheduleResult
}

extension LongCooldownDisplay {
    /// The floating window's line for the answer, when no Live Activity runs:
    /// "Reminder set for 14:32 · Alarm", or "Reminder not set". Nil for what
    /// only the Island shows.
    var windowNotice: String? {
        switch phase {
        case .set:
            let time = firstEnd.formatted(date: .omitted, time: .shortened)
            let methodName = switch method {
            case .alarm: String(localized: "Alarm", comment: "How a long cooldown's reminder goes off: an alarm, as the Clock app's.")
            case .notification, nil: String(localized: "Notification", comment: "How a long cooldown's reminder goes off: a notification.")
            }
            return String(localized: "Reminder set for \(time) · \(methodName)",
                          comment: "Floating window, for a few seconds after a long cooldown's reminder was scheduled while no Live Activity runs. First: when it goes off. Second: Notification or Alarm.")
        case .notSet:
            return String(localized: "Reminder not set",
                          comment: "Dynamic Island and Lock Screen, for four seconds when a long cooldown's reminder could not be scheduled.")
        case .asking, .done:
            return nil
        }
    }
}
