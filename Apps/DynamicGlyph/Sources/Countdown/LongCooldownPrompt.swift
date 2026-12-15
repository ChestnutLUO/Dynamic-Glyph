import Foundation
import GlyphRecognition

extension GlyphDisplaySnapshot {
    /// How long a sign of a hack keeps the Island busy after the last frame
    /// that showed one: the signs flicker while Glyphs are drawn and
    /// presented, and a hack's screens follow each other within a second or
    /// two.
    static let hackSignHold: Double = 5

    /// The frame's part of the Island being busy, so a long cooldown's
    /// question waits: a hack on screen (`hackOver` itself, not the content's
    /// `isHackOver`, which also trusts the phase), the command, presentation
    /// or input phase, a sign of a hack in the last `hackSignHold` seconds,
    /// or gear waiting, being read or its result showing. Gear-only capture
    /// between drops (`watching`) is not busy. The short cooldown's part is
    /// `CountdownDisplayPlan.shortBusyUntil(at:)`.
    ///
    /// `hackSignUptime`: the arrival of the last frame showing the node array,
    /// the slot strip, the input countdown or a command notice
    /// (`LiveGlyphUpdate.hackSignUptime`). The phase needs the game's header,
    /// which the floating window can cover: an iPhone 17 Pro,
    /// tracked no phase at all through a hack while the window was open, and
    /// the drone's question opened over its Glyphs.
    func keepsIslandBusy(atUptime now: Double, hackSignUptime: Double?) -> Bool {
        if !hackOver { return true }
        if let sign = hackSignUptime, now - sign < Self.hackSignHold { return true }
        switch state {
        case .command, .presenting, .input: return true
        case .inactive, .completed, .interrupted: break
        }
        guard let gear = visibleGear(atUptime: now) else { return false }
        return gear.state != .watching
    }
}

/// What becomes of a long cooldown once it is found, on a clock handed to it:
/// the reminder scheduled at once (Always remind), or a question on the
/// Dynamic Island (Ask), and the few seconds of answer after either.
///
/// The question never competes with the hack it follows. While the Island is
/// busy (`setBusy`: a hack, the command or input phase, a sign of a hack on
/// screen, gear being read or its result, a short cooldown's Ready or its
/// alert's first ten seconds) it
/// is hidden, and it comes back without a second alert. The drone's question
/// also waits `droneQuestionDelay` after the drone's cooldown is found, since
/// the player who moves the drone usually hacks from it right away, before
/// the busy rule can see the hack. Only idle time counts towards
/// `idleTimeout`, after which it counts as No; it ends at once when its
/// cooldown does. A question for another group waits until this one is
/// answered, times out or ends. Stop ends every question as unanswered.
///
/// Every answer that leaves no reminder keeps its group, as `declined` for a
/// No, `cancelled` for a Cancel and `notReminded` for one missed, so the
/// reminder list can still offer `Remind me` until the cooldown ends. Under
/// Always remind, a new cooldown joining a missed or declined group
/// schedules it again; under Ask a No stands, and a Cancel always does.
/// When a group with a reminder ends while capture runs, the Island says so
/// for `answerSeconds`, quietly, under the same busy rule as an answer.
struct LongCooldownPrompt {
    static let idleTimeout: TimeInterval = 300
    /// How long "✓ 14:32", or "Reminder not set", shows once seen.
    static let answerSeconds: TimeInterval = 4
    /// An answer still unseen this long after it came is dropped: the Island
    /// was busy throughout, and it would no longer be news.
    static let answerPatience: TimeInterval = 60
    /// How long the drone's question waits after its cooldown is found. On
    /// that phone the drone hack's command came 2.6 s after the
    /// timer's first read and its Glyphs 5.2 s after: a question asked at
    /// once would open the Island over them. A hack begun within this time
    /// keeps it waiting by the busy rule.
    static let droneQuestionDelay: TimeInterval = 15

    enum Effect: Equatable {
        /// Schedule this group's reminder with the system now, and report the
        /// result with `scheduled(_:result:at:)`.
        case schedule(LongCooldownCluster)
    }

    private struct Question: Equatable {
        let clusterID: String
        /// Idle seconds before `idleSince`.
        var idle: TimeInterval = 0
        /// Since when the question has been shown; nil while busy or held.
        var idleSince: Date?
        /// Its alert has been taken (`takeAlert`); it never alerts again.
        var alerted = false
        /// Not shown before this, busy or not (`droneQuestionDelay`).
        var notBefore: Date? = nil

        func idleTime(at now: Date) -> TimeInterval {
            idle + (idleSince.map { now.timeIntervalSince($0) } ?? 0)
        }

        func isDue(at now: Date) -> Bool {
            notBefore.map { now.timeIntervalSince($0) >= -0.001 } ?? true
        }
    }

    private struct Answer: Equatable {
        let clusterID: String
        let phase: LongCooldownDisplay.Phase
        let reason: LongCooldownDisplay.NotSetReason?
        let came: Date
        var shownSince: Date?
        /// The group as it was at its end, for `.done`: by then it is gone
        /// from `clusters`.
        var ended: LongCooldownCluster? = nil
    }

    private(set) var clusters: LongCooldownClusters
    private(set) var isBusy = false
    private var question: Question?
    /// Groups whose question waits for the open one, in the order found.
    private var waiting: [String] = []
    /// When a waiting group's question may first show, for the drone's.
    private var questionNotBefore: [String: Date] = [:]
    private var answer: Answer?

    init(clusters: LongCooldownClusters = LongCooldownClusters()) {
        self.clusters = clusters
    }

    /// The open question's group, shown or not.
    var questionClusterID: String? { question?.clusterID }

    /// A long cooldown was read for the first time. `mode` nil: reminders
    /// are off. `canAsk`: a Live Activity is running to ask on.
    mutating func found(_ kind: CountdownKind, end: Date, mode: LongCooldownMode?, canAsk: Bool,
                        at now: Date) -> [Effect] {
        guard end > now, let mode, mode != .never, mode == .always || canAsk else { return [] }
        switch clusters.place(kind, end: end, newStatus: mode == .always ? .scheduling : .asking) {
        case .known:
            return []
        case .joined(let id):
            guard let cluster = clusters[id] else { return [] }
            // An open question shows the new count and span by itself; a
            // group already scheduled says so again.
            if cluster.isScheduled {
                answered(id, phase: .set, reason: nil, at: now)
                return []
            }
            // A group left without a reminder under Always remind tries
            // again: permission may have been given since, or the group was
            // answered No under Ask before the switch. Ask keeps the No; a
            // Cancel is never undone by a cooldown joining.
            guard mode == .always, cluster.status == .notReminded || cluster.status == .declined else { return [] }
            clusters.setStatus(.scheduling, of: id)
            return [.schedule(cluster)]
        case .started(let cluster):
            if mode == .always { return [.schedule(cluster)] }
            waiting.append(cluster.id)
            if kind == .drone { questionNotBefore[cluster.id] = now.addingTimeInterval(Self.droneQuestionDelay) }
            openNextQuestion(at: now)
            return []
        }
    }

    /// The Island became busy, or idle again.
    mutating func setBusy(_ busy: Bool, at now: Date) {
        guard busy != isBusy else { return }
        isBusy = busy
        if var open = question {
            if busy {
                open.idle = open.idleTime(at: now)
                open.idleSince = nil
            } else {
                open.idleSince = open.isDue(at: now) ? now : nil
            }
            question = open
        }
        if !busy, answer != nil, answer?.shownSince == nil, question == nil { answer?.shownSince = now }
    }

    /// The player's answer, from the Island's buttons or the reminder list.
    /// `Remind me` schedules a group that is asking or has no reminder,
    /// missed, declined or cancelled alike; an answer for a group already
    /// scheduled, or gone, changes nothing.
    mutating func answer(_ id: String, remind: Bool, at now: Date) -> [Effect] {
        guard let cluster = clusters[id] else { return [] }
        let open = cluster.status == .asking || cluster.hasNoReminder
        if question?.clusterID == id { question = nil }
        waiting.removeAll { $0 == id }
        defer { openNextQuestion(at: now) }
        guard open else { return [] }
        guard remind else {
            clusters.setStatus(.declined, of: id)
            return []
        }
        clusters.setStatus(.scheduling, of: id)
        return [.schedule(cluster)]
    }

    /// The scheduler's result for group `id`.
    mutating func scheduled(_ id: String, result: LongCooldownScheduleResult, at now: Date) {
        guard clusters[id] != nil else { return }
        switch result {
        case .scheduled(let method, let requestID):
            clusters.setStatus(.scheduled(method: method, requestID: requestID), of: id)
            answered(id, phase: .set, reason: nil, at: now)
        case .notSet(let reason):
            clusters.setStatus(.notReminded, of: id)
            answered(id, phase: .notSet, reason: reason, at: now)
        }
        openNextQuestion(at: now)
    }

    /// A reminder listed as scheduled was cancelled, or found missing from
    /// the system before its group ended: the group has no reminder now,
    /// and leaves Home.
    mutating func cancelled(_ id: String) {
        guard clusters[id]?.isScheduled == true else { return }
        clusters.setStatus(.cancelled, of: id)
    }

    /// "When found" changed, reminders were turned off, or the Island went
    /// away: open and waiting questions end unanswered.
    mutating func modeChanged(at now: Date) {
        endQuestions()
        openNextQuestion(at: now)
    }

    /// Capture stopped: questions end unanswered, and no answer is left to
    /// show. Scheduled reminders stay with the system.
    mutating func stop() {
        endQuestions()
        answer = nil
        isBusy = false
    }

    /// Ends what ended by `now`: questions and groups whose first end has
    /// come, a question idle for `idleTimeout`, an answer shown for
    /// `answerSeconds` or unseen for `answerPatience`. A group with a
    /// reminder that ends while `islandRunning` shows `.done` as an answer
    /// does, in place of any answer still showing.
    mutating func advance(to now: Date, islandRunning: Bool) {
        let reached = clusters.all.filter {
            $0.isScheduled && $0.firstEnd <= now && now.timeIntervalSince($0.firstEnd) < Self.answerPatience
        }
        let ended = clusters.dropEnded(at: now)
        if let open = question, ended.contains(open.clusterID) { question = nil }
        waiting.removeAll { ended.contains($0) }
        if var open = question, open.idleSince == nil, !isBusy, open.isDue(at: now) {
            open.idleSince = now
            question = open
        }
        if let open = question, open.idleTime(at: now) >= Self.idleTimeout - 0.001 {
            clusters.setStatus(.notReminded, of: open.clusterID)
            question = nil
        }
        if let shown = answer {
            if ended.contains(shown.clusterID) {
                answer = nil
            } else if let since = shown.shownSince {
                if now.timeIntervalSince(since) >= Self.answerSeconds - 0.001 { answer = nil }
            } else if now.timeIntervalSince(shown.came) >= Self.answerPatience {
                answer = nil
            } else if !isBusy, question == nil {
                answer?.shownSince = now
            }
        }
        if islandRunning, let last = reached.max(by: { $0.firstEnd < $1.firstEnd }) {
            answer = Answer(clusterID: last.id, phase: .done, reason: nil, came: last.firstEnd,
                            shownSince: isBusy || question != nil ? nil : now, ended: last)
        }
        openNextQuestion(at: now)
    }

    /// What the Island shows at `now`: nothing while busy; otherwise the open
    /// question once it may show, or the answer being shown.
    func display(at now: Date) -> LongCooldownDisplay? {
        guard !isBusy else { return nil }
        if let open = question, let cluster = clusters[open.clusterID] {
            return open.idleSince != nil ? cluster.display(.asking) : nil
        }
        if let shown = answer, shown.shownSince != nil, let cluster = clusters[shown.clusterID] ?? shown.ended {
            return cluster.display(shown.phase, reason: shown.reason)
        }
        return nil
    }

    /// The question's alert, once, the first time it is shown: a question
    /// opened while busy alerts when it first shows; one that returns after
    /// a hack does not alert again.
    mutating func takeAlert() -> CountdownKind? {
        guard !isBusy, var open = question, open.idleSince != nil, !open.alerted,
              let kind = clusters[open.clusterID]?.kind else { return nil }
        open.alerted = true
        question = open
        return kind
    }

    /// When `advance` next has something to do; nil when nothing ends by
    /// itself.
    func nextWake(after now: Date) -> Date? {
        var moments = clusters.all.map(\.firstEnd)
        if let open = question, let since = open.idleSince {
            moments.append(since.addingTimeInterval(Self.idleTimeout - open.idle))
        } else if let open = question, let due = open.notBefore {
            moments.append(due)
        }
        if let shown = answer {
            moments.append(shown.shownSince.map { $0.addingTimeInterval(Self.answerSeconds) }
                           ?? shown.came.addingTimeInterval(Self.answerPatience))
        }
        return moments.filter { $0 > now }.min()
    }

    private mutating func answered(_ id: String, phase: LongCooldownDisplay.Phase,
                                   reason: LongCooldownDisplay.NotSetReason?, at now: Date) {
        answer = Answer(clusterID: id, phase: phase, reason: reason, came: now,
                        shownSince: isBusy || question != nil ? nil : now)
    }

    private mutating func endQuestions() {
        for id in waiting + (question.map { [$0.clusterID] } ?? []) {
            clusters.setStatus(.notReminded, of: id)
        }
        question = nil
        waiting = []
        questionNotBefore = [:]
    }

    /// Opens the first waiting question once no question is open and no
    /// answer is coming or still to be shown, so an answer is not hidden by
    /// the next question the moment it comes.
    private mutating func openNextQuestion(at now: Date) {
        guard question == nil, answer == nil, !clusters.all.contains(where: { $0.status == .scheduling }) else {
            return
        }
        waiting.removeAll { clusters[$0]?.status != .asking }
        questionNotBefore = questionNotBefore.filter { waiting.contains($0.key) }
        guard let id = waiting.first else { return }
        waiting.removeFirst()
        let due = questionNotBefore.removeValue(forKey: id)
        var opened = Question(clusterID: id, notBefore: due)
        if !isBusy, opened.isDue(at: now) { opened.idleSince = now }
        question = opened
    }
}
