import AVFoundation
import Foundation
import Testing
import GlyphRecognition

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

@Suite("Long cooldown groups")
struct LongCooldownClusterTests {
    @Test("A group is anchored on its first end; a later end within five minutes joins without moving it, and groups never chain")
    func anchoredWindow() throws {
        var clusters = LongCooldownClusters()
        guard case .started(let first) = clusters.place(.drone, end: at(1000), newStatus: .asking) else {
            Issue.record("first end starts a group")
            return
        }
        #expect(clusters.place(.drone, end: at(1200), newStatus: .asking) == .joined(first.id))
        #expect(clusters.place(.drone, end: at(1300), newStatus: .asking) == .joined(first.id), "the window's last second")
        let group = try #require(clusters[first.id])
        #expect(group.firstEnd == at(1000) && group.lastEnd == at(1300) && group.count == 3)
        #expect(clusters.place(.drone, end: at(1301), newStatus: .asking) == .known,
                "within two seconds of a joiner: the same cooldown read again")
        guard case .started(let second) = clusters.place(.drone, end: at(1310), newStatus: .asking) else {
            Issue.record("past the window, though within five minutes of the last joiner: a group of its own")
            return
        }
        #expect(second.firstEnd == at(1310))
        guard case .started = clusters.place(.drone, end: at(900), newStatus: .asking) else {
            Issue.record("an end before a group's first starts its own group")
            return
        }
    }

    @Test("The same cooldown read again is known; another kind never joins")
    func knownAndKinds() {
        var clusters = LongCooldownClusters()
        _ = clusters.place(.drone, end: at(1000), newStatus: .asking)
        #expect(clusters.place(.drone, end: at(1001.5), newStatus: .asking) == .known)
        #expect(clusters.place(.drone, end: at(998.5), newStatus: .asking) == .known)
        guard case .started = clusters.place(.portal, end: at(1100), newStatus: .asking) else {
            Issue.record("another kind never joins")
            return
        }
    }

    @Test("Burnouts join among themselves within five minutes and never with the drone")
    func burnoutGroups() throws {
        var clusters = LongCooldownClusters()
        guard case .started(let drone) = clusters.place(.drone, end: at(1000), newStatus: .asking) else {
            Issue.record("the drone starts a group")
            return
        }
        guard case .started(let burnout) = clusters.place(.burnout, end: at(1010), newStatus: .asking) else {
            Issue.record("a burnout never joins the drone")
            return
        }
        #expect(clusters.place(.burnout, end: at(1250), newStatus: .asking) == .joined(burnout.id))
        #expect(clusters.place(.burnout, end: at(1011), newStatus: .asking) == .known, "the same burnout read again")
        #expect(clusters.place(.drone, end: at(1100), newStatus: .asking) == .joined(drone.id))
        let group = try #require(clusters[burnout.id])
        #expect(group.kind == .burnout && group.count == 2 && group.lastEnd == at(1250))
        guard case .started = clusters.place(.burnout, end: at(1311), newStatus: .asking) else {
            Issue.record("past the first burnout's window: a group of its own")
            return
        }
    }

    @Test("Groups end at their first end; after a relaunch none is left asking or being scheduled")
    func endsAndRestore() {
        var clusters = LongCooldownClusters()
        _ = clusters.place(.drone, end: at(100), newStatus: .asking)
        _ = clusters.place(.drone, end: at(1000), newStatus: .scheduling)
        _ = clusters.place(.drone, end: at(2000), newStatus: .asking)
        clusters.setStatus(.scheduled(method: .alarm, requestID: "A"), of: clusters.all[2].id)
        let restored = clusters.restored(at: at(200))
        #expect(restored.all.count == 2)
        #expect(restored.all.map(\.status) == [.notReminded, .scheduled(method: .alarm, requestID: "A")])
        #expect(clusters.dropEnded(at: at(1000)).count == 2)
    }

    @Test("Groups survive being saved and read back")
    func codable() throws {
        var clusters = LongCooldownClusters()
        _ = clusters.place(.drone, end: at(1000), newStatus: .asking)
        _ = clusters.place(.drone, end: at(1100), newStatus: .asking)
        clusters.setStatus(.scheduled(method: .notification, requestID: "long-cooldown.x"), of: clusters.all[0].id)
        let data = try JSONEncoder().encode(clusters.all)
        let back = try JSONDecoder().decode([LongCooldownCluster].self, from: data)
        #expect(back == clusters.all)
    }

    @Test("Saved groups from before declined and cancelled decode as before; the new statuses round-trip")
    func statusDecoding() throws {
        // As the build before `declined` and `cancelled` saved them (JSONEncoder, dates as reference seconds).
        let saved = Data("""
        [{"kind":"drone","firstEnd":800001000,"ends":[800001000],"status":{"notReminded":{}}},
         {"kind":"drone","firstEnd":800002000,"ends":[800002000,800002100],"status":{"scheduled":{"method":"alarm","requestID":"A"}}}]
        """.utf8)
        let old = try JSONDecoder().decode([LongCooldownCluster].self, from: saved)
        #expect(old.map(\.status) == [.notReminded, .scheduled(method: .alarm, requestID: "A")])
        #expect(old[1].count == 2 && old[0].firstEnd == at(1000))

        var clusters = LongCooldownClusters()
        _ = clusters.place(.drone, end: at(1000), newStatus: .asking)
        _ = clusters.place(.drone, end: at(2000), newStatus: .asking)
        clusters.setStatus(.declined, of: clusters.all[0].id)
        clusters.setStatus(.cancelled, of: clusters.all[1].id)
        let back = try JSONDecoder().decode([LongCooldownCluster].self, from: JSONEncoder().encode(clusters.all))
        #expect(back.map(\.status) == [.declined, .cancelled])
        #expect(clusters.restored(at: at(0)).all.map(\.status) == [.declined, .cancelled], "a relaunch keeps them")
    }

    @Test("Home shows reminders still to go off and missed questions, never declined or cancelled groups")
    func homeFilter() {
        func cluster(_ status: LongCooldownCluster.Status) -> LongCooldownCluster {
            LongCooldownCluster(kind: .drone, end: at(1000), status: status)
        }
        #expect(cluster(.scheduled(method: .alarm, requestID: "A")).isShownOnHome)
        #expect(cluster(.notReminded).isShownOnHome, "missed: Remind me on Home")
        for status in [LongCooldownCluster.Status.declined, .cancelled, .asking, .scheduling] {
            #expect(!cluster(status).isShownOnHome, "\(status)")
        }
        // The Settings list offers Remind me for every group without a reminder.
        #expect([LongCooldownCluster.Status.notReminded, .declined, .cancelled].allSatisfy { cluster($0).hasNoReminder })
        #expect([LongCooldownCluster.Status.asking, .scheduling, .scheduled(method: .notification, requestID: "N")]
            .allSatisfy { !cluster($0).hasNoReminder })
    }

    @Test("A reminder falls back only to a method already allowed")
    func fallbackAllowedOnly() {
        #expect(ReminderMethod.order(preferred: .alarm, allowed: [.alarm, .notification]) == [.alarm, .notification])
        #expect(ReminderMethod.order(preferred: .alarm, allowed: [.notification]) == [.notification])
        #expect(ReminderMethod.order(preferred: .notification, allowed: [.alarm]) == [.alarm])
        #expect(ReminderMethod.order(preferred: .notification, allowed: [.notification, .alarm]) == [.notification, .alarm])
        #expect(ReminderMethod.order(preferred: .alarm, allowed: []).isEmpty)
    }
}

@Suite("Long cooldown question")
struct LongCooldownPromptTests {
    private func scheduled(_ effects: [LongCooldownPrompt.Effect]) -> [String] {
        effects.map { effect in
            switch effect {
            case .schedule(let cluster): return cluster.id
            }
        }
    }

    @Test("Always remind schedules at once; the answer shows four seconds once seen, only if it was set")
    func alwaysRemind() throws {
        var prompt = LongCooldownPrompt()
        let effects = prompt.found(.drone, end: at(3000), mode: .always, canAsk: false, at: at(0))
        let id = try #require(scheduled(effects).first)
        #expect(prompt.display(at: at(0)) == nil, "nothing to show before the scheduler answers")
        prompt.scheduled(id, result: .scheduled(method: .alarm, requestID: "A"), at: at(1))
        let shown = try #require(prompt.display(at: at(1)))
        #expect(shown.phase == .set && shown.method == .alarm && shown.firstEnd == at(3000))
        prompt.advance(to: at(4.9), islandRunning: false)
        #expect(prompt.display(at: at(4.9)) != nil)
        prompt.advance(to: at(5), islandRunning: false)
        #expect(prompt.display(at: at(5)) == nil)
        #expect(prompt.clusters[id]?.status == .scheduled(method: .alarm, requestID: "A"))

        var refused = LongCooldownPrompt()
        let otherEffects = refused.found(.drone, end: at(3000), mode: .always, canAsk: true, at: at(0))
        let other = try #require(scheduled(otherEffects).first)
        refused.scheduled(other, result: .notSet(.notAllowed), at: at(1))
        let notSet = try #require(refused.display(at: at(1)))
        #expect(notSet.phase == .notSet && notSet.reason == .notAllowed && notSet.method == nil, "never a tick without a schedule")
        #expect(refused.clusters[other]?.status == .notReminded)
    }

    @Test("Reminders off, Never, or Ask without an Island: nothing")
    func nothing() {
        var prompt = LongCooldownPrompt()
        #expect(prompt.found(.drone, end: at(3000), mode: nil, canAsk: true, at: at(0)).isEmpty)
        #expect(prompt.found(.drone, end: at(3000), mode: .never, canAsk: true, at: at(0)).isEmpty)
        #expect(prompt.found(.drone, end: at(3000), mode: .ask, canAsk: false, at: at(0)).isEmpty)
        #expect(prompt.clusters.all.isEmpty && prompt.display(at: at(0)) == nil)
    }

    @Test("The question alerts once as it first shows, hides while busy, and comes back quietly")
    func busyHidesQuestion() throws {
        var prompt = LongCooldownPrompt()
        prompt.setBusy(true, at: at(0))
        #expect(prompt.found(.portal, end: at(3000), mode: .ask, canAsk: true, at: at(0)).isEmpty)
        #expect(prompt.display(at: at(0)) == nil && prompt.takeAlert() == nil, "found while busy: hidden, its alert owed")
        prompt.setBusy(false, at: at(5))
        #expect(prompt.display(at: at(5))?.phase == .asking)
        #expect(prompt.takeAlert() == .portal)
        #expect(prompt.takeAlert() == nil, "one alert")
        prompt.setBusy(true, at: at(10))
        #expect(prompt.display(at: at(10)) == nil)
        prompt.setBusy(false, at: at(20))
        #expect(prompt.display(at: at(20))?.phase == .asking)
        #expect(prompt.takeAlert() == nil, "back after a hack without a second alert")
    }

    @Test("The drone's question waits fifteen seconds after its cooldown is found, and longer while a hack is on")
    func droneQuestionWaits() throws {
        // Idle throughout: it shows, and alerts, at fifteen seconds.
        var idle = LongCooldownPrompt()
        #expect(idle.found(.drone, end: at(3590), mode: .ask, canAsk: true, at: at(0)).isEmpty)
        let id = try #require(idle.questionClusterID)
        #expect(idle.display(at: at(0)) == nil && idle.takeAlert() == nil)
        #expect(idle.nextWake(after: at(0)) == at(LongCooldownPrompt.droneQuestionDelay))
        idle.advance(to: at(14.9), islandRunning: true)
        #expect(idle.display(at: at(14.9)) == nil && idle.takeAlert() == nil)
        idle.advance(to: at(15), islandRunning: true)
        #expect(idle.display(at: at(15))?.phase == .asking)
        #expect(idle.takeAlert() == .drone)
        // Its five idle minutes count from when it first shows.
        #expect(idle.nextWake(after: at(15)) == at(315))
        idle.advance(to: at(314.9), islandRunning: true)
        #expect(idle.display(at: at(314.9))?.phase == .asking)
        idle.advance(to: at(315), islandRunning: true)
        #expect(idle.display(at: at(315)) == nil && idle.clusters[id]?.status == .notReminded)

        // The drone hack begins at 2.6 s and its panels are read until 40 s:
        // it waits for them, then shows with its alert.
        var hacked = LongCooldownPrompt()
        _ = hacked.found(.drone, end: at(3590), mode: .ask, canAsk: true, at: at(0))
        hacked.setBusy(true, at: at(2.6))
        hacked.advance(to: at(15), islandRunning: true)
        #expect(hacked.display(at: at(15)) == nil && hacked.takeAlert() == nil, "not over the hack")
        hacked.setBusy(false, at: at(40))
        #expect(hacked.display(at: at(40))?.phase == .asking)
        #expect(hacked.takeAlert() == .drone, "the alert it was owed")

        // A hack over before fifteen seconds: still the fifteen seconds.
        var quick = LongCooldownPrompt()
        _ = quick.found(.drone, end: at(3590), mode: .ask, canAsk: true, at: at(0))
        quick.setBusy(true, at: at(2))
        quick.setBusy(false, at: at(10))
        #expect(quick.display(at: at(10)) == nil && quick.takeAlert() == nil)
        quick.advance(to: at(15), islandRunning: true)
        #expect(quick.display(at: at(15))?.phase == .asking)

        // Answered from the reminder list before it shows: never shown.
        var listed = LongCooldownPrompt()
        _ = listed.found(.drone, end: at(3590), mode: .ask, canAsk: true, at: at(0))
        let listedID = try #require(listed.questionClusterID)
        #expect(scheduled(listed.answer(listedID, remind: true, at: at(5))) == [listedID])
        listed.advance(to: at(15), islandRunning: true)
        #expect(listed.display(at: at(15)) == nil && listed.takeAlert() == nil)

        // A portal's question does not wait.
        var portal = LongCooldownPrompt()
        _ = portal.found(.portal, end: at(3590), mode: .ask, canAsk: true, at: at(0))
        #expect(portal.display(at: at(0))?.phase == .asking)
    }

    @Test("A burnout's question shows at once with its own alert, and a second burnout joins it")
    func burnoutQuestion() throws {
        var prompt = LongCooldownPrompt()
        #expect(prompt.found(.burnout, end: at(12_545), mode: .ask, canAsk: true, at: at(0)).isEmpty)
        let shown = try #require(prompt.display(at: at(0)))
        #expect(shown.phase == .asking && shown.kind == .burnout && shown.count == 1)
        #expect(prompt.takeAlert() == .burnout, "no drone hold")
        _ = prompt.found(.burnout, end: at(12_700), mode: .ask, canAsk: true, at: at(20))
        #expect(prompt.display(at: at(20))?.count == 2 && prompt.takeAlert() == nil)
        _ = prompt.found(.drone, end: at(12_600), mode: .ask, canAsk: true, at: at(21))
        #expect(prompt.display(at: at(21))?.kind == .burnout, "the drone waits for its own question")
    }

    @Test("Only idle time counts towards the five minute timeout, which counts as No")
    func idleTimeout() throws {
        var prompt = LongCooldownPrompt()
        _ = prompt.found(.portal, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let id = try #require(prompt.questionClusterID)
        _ = prompt.takeAlert()
        prompt.setBusy(true, at: at(200))
        prompt.setBusy(false, at: at(800))
        #expect(prompt.nextWake(after: at(800)) == at(900), "200 s idle before, 100 s to go")
        prompt.advance(to: at(899), islandRunning: false)
        #expect(prompt.display(at: at(899))?.phase == .asking)
        prompt.advance(to: at(900), islandRunning: false)
        #expect(prompt.display(at: at(900)) == nil)
        #expect(prompt.clusters[id]?.status == .notReminded, "the list keeps Remind me")
    }

    @Test("The question ends the moment its cooldown does, and its group with it")
    func expiresAtEnd() throws {
        var prompt = LongCooldownPrompt()
        // Ending before the five idle minutes are up.
        _ = prompt.found(.portal, end: at(250), mode: .ask, canAsk: true, at: at(0))
        #expect(prompt.nextWake(after: at(0)) == at(250))
        prompt.advance(to: at(249), islandRunning: false)
        #expect(prompt.display(at: at(249))?.phase == .asking)
        prompt.advance(to: at(250), islandRunning: false)
        #expect(prompt.display(at: at(250)) == nil && prompt.clusters.all.isEmpty)
    }

    @Test("A reminder's moment shows for four seconds while capture runs, waits while busy, and never without a reminder or an Island")
    func doneAtEnd() throws {
        var prompt = LongCooldownPrompt()
        let effects = prompt.found(.drone, end: at(600), mode: .always, canAsk: true, at: at(0))
        let id = try #require(scheduled(effects).first)
        prompt.scheduled(id, result: .scheduled(method: .notification, requestID: "N"), at: at(1))
        prompt.advance(to: at(5), islandRunning: true)
        #expect(prompt.display(at: at(5)) == nil)
        #expect(prompt.nextWake(after: at(5)) == at(600))
        prompt.advance(to: at(600), islandRunning: true)
        let done = try #require(prompt.display(at: at(600)))
        #expect(done.phase == .done && done.clusterID == id && done.method == .notification)
        #expect(prompt.clusters.all.isEmpty && prompt.takeAlert() == nil, "the group ends; no alert of its own")
        prompt.advance(to: at(603.9), islandRunning: true)
        #expect(prompt.display(at: at(603.9))?.phase == .done)
        prompt.advance(to: at(604), islandRunning: true)
        #expect(prompt.display(at: at(604)) == nil)

        var busy = LongCooldownPrompt()
        let busyEffects = busy.found(.drone, end: at(600), mode: .always, canAsk: true, at: at(0))
        let busyID = try #require(scheduled(busyEffects).first)
        busy.scheduled(busyID, result: .scheduled(method: .alarm, requestID: "A"), at: at(1))
        busy.advance(to: at(5), islandRunning: true)
        busy.setBusy(true, at: at(590))
        busy.advance(to: at(600), islandRunning: true)
        #expect(busy.display(at: at(600)) == nil, "hidden during a hack")
        busy.setBusy(false, at: at(630))
        #expect(busy.display(at: at(630))?.phase == .done, "shown once the hack is over")

        var unanswered = LongCooldownPrompt()
        _ = unanswered.found(.drone, end: at(600), mode: .ask, canAsk: true, at: at(0))
        let unansweredID = try #require(unanswered.questionClusterID)
        _ = unanswered.answer(unansweredID, remind: false, at: at(10))
        unanswered.advance(to: at(600), islandRunning: true)
        #expect(unanswered.display(at: at(600)) == nil, "no reminder, nothing to say")

        var windowOnly = LongCooldownPrompt()
        let windowEffects = windowOnly.found(.drone, end: at(600), mode: .always, canAsk: false, at: at(0))
        let windowID = try #require(scheduled(windowEffects).first)
        windowOnly.scheduled(windowID, result: .scheduled(method: .notification, requestID: "W"), at: at(1))
        windowOnly.advance(to: at(5), islandRunning: false)
        windowOnly.advance(to: at(600), islandRunning: false)
        #expect(windowOnly.display(at: at(600)) == nil && windowOnly.clusters.all.isEmpty)
    }

    @Test("Remind me schedules; No leaves Remind me in the list; an answer for a group already set changes nothing")
    func answers() throws {
        var prompt = LongCooldownPrompt()
        _ = prompt.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let id = try #require(prompt.questionClusterID)
        #expect(scheduled(prompt.answer(id, remind: true, at: at(10))) == [id])
        #expect(prompt.display(at: at(10)) == nil, "the buttons go at once")
        prompt.scheduled(id, result: .scheduled(method: .notification, requestID: "N"), at: at(10.5))
        #expect(prompt.display(at: at(10.5))?.phase == .set)
        #expect(prompt.answer(id, remind: true, at: at(11)).isEmpty, "a second tap schedules nothing more")

        var declined = LongCooldownPrompt()
        _ = declined.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let other = try #require(declined.questionClusterID)
        #expect(declined.answer(other, remind: false, at: at(10)).isEmpty)
        #expect(declined.clusters[other]?.status == .declined && declined.display(at: at(10)) == nil)
        #expect(scheduled(declined.answer(other, remind: true, at: at(60))) == [other], "Remind me from the list")
    }

    @Test("A later cooldown within the group's window joins the open question; another waits until it is answered")
    func joinAndWait() throws {
        var prompt = LongCooldownPrompt()
        _ = prompt.found(.portal, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let id = try #require(prompt.questionClusterID)
        _ = prompt.takeAlert()
        _ = prompt.found(.portal, end: at(3200), mode: .ask, canAsk: true, at: at(5))
        let shown = try #require(prompt.display(at: at(5)))
        #expect(shown.count == 2 && shown.lastEnd == at(3200) && shown.firstEnd == at(3000))
        #expect(prompt.takeAlert() == nil, "joining sends no new alert")
        _ = prompt.found(.drone, end: at(3100), mode: .ask, canAsk: true, at: at(6))
        #expect(prompt.questionClusterID == id, "another kind waits")
        #expect(prompt.answer(id, remind: false, at: at(10)).isEmpty)
        // The drone's question opens now, and still keeps to its fifteen
        // seconds from when the drone was found.
        #expect(prompt.questionClusterID != nil && prompt.display(at: at(10)) == nil && prompt.takeAlert() == nil)
        #expect(prompt.nextWake(after: at(10)) == at(21))
        prompt.advance(to: at(21), islandRunning: true)
        let next = try #require(prompt.display(at: at(21)))
        #expect(next.kind == .drone && next.phase == .asking)
        #expect(prompt.takeAlert() == .drone)
    }

    @Test("A cooldown joining a group without a reminder schedules it again under Always remind; under Ask the No stands")
    func joinNotReminded() throws {
        // Answered No under Ask, then switched to Always remind.
        var switched = LongCooldownPrompt()
        _ = switched.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let id = try #require(switched.questionClusterID)
        _ = switched.answer(id, remind: false, at: at(10))
        #expect(scheduled(switched.found(.drone, end: at(3200), mode: .always, canAsk: true, at: at(20))) == [id])
        #expect(switched.clusters[id]?.status == .scheduling)
        #expect(switched.clusters[id]?.count == 2, "the joiner is in the group scheduled")
        #expect(switched.found(.drone, end: at(3250), mode: .always, canAsk: true, at: at(21)).isEmpty,
                "nothing more while the scheduler is busy with it")
        switched.scheduled(id, result: .scheduled(method: .alarm, requestID: "A"), at: at(22))
        #expect(switched.display(at: at(22))?.phase == .set)

        // Refused under Always remind, then allowed: the next joiner tries again.
        var refused = LongCooldownPrompt()
        let first = try #require(scheduled(refused.found(.drone, end: at(3000), mode: .always, canAsk: false, at: at(0))).first)
        refused.scheduled(first, result: .notSet(.notAllowed), at: at(1))
        #expect(refused.clusters[first]?.status == .notReminded)
        #expect(scheduled(refused.found(.drone, end: at(3100), mode: .always, canAsk: false, at: at(30))) == [first])
        #expect(refused.found(.drone, end: at(3101), mode: .always, canAsk: false, at: at(31)).isEmpty,
                "the same cooldown read again is no joiner")

        // Ask: the No stands, and Remind me stays in the list.
        var declined = LongCooldownPrompt()
        _ = declined.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let other = try #require(declined.questionClusterID)
        _ = declined.answer(other, remind: false, at: at(10))
        #expect(declined.found(.drone, end: at(3200), mode: .ask, canAsk: true, at: at(20)).isEmpty)
        #expect(declined.clusters[other]?.status == .declined && declined.clusters[other]?.count == 2)
        #expect(declined.questionClusterID == nil && declined.display(at: at(20)) == nil, "not asked again")
    }

    @Test("No is declined, Cancel is cancelled, a timeout or Stop is missed; Remind me from Settings turns any of them back on")
    func whyNoReminder() throws {
        var prompt = LongCooldownPrompt()
        _ = prompt.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        let no = try #require(prompt.questionClusterID)
        _ = prompt.answer(no, remind: false, at: at(5))
        #expect(prompt.clusters[no]?.status == .declined)

        let set = try #require(scheduled(prompt.found(.drone, end: at(4000), mode: .always, canAsk: true, at: at(10))).first)
        prompt.scheduled(set, result: .scheduled(method: .alarm, requestID: "A"), at: at(11))
        prompt.cancelled(set)
        #expect(prompt.clusters[set]?.status == .cancelled)
        #expect(prompt.found(.drone, end: at(4100), mode: .always, canAsk: true, at: at(20)).isEmpty,
                "a Cancel is never undone by a cooldown joining")
        #expect(prompt.clusters[set]?.status == .cancelled)

        prompt.advance(to: at(25), islandRunning: false)
        _ = prompt.found(.portal, end: at(5000), mode: .ask, canAsk: true, at: at(30))
        let timedOut = try #require(prompt.questionClusterID, "asked once the Reminder set answer has gone")
        prompt.advance(to: at(30 + LongCooldownPrompt.idleTimeout), islandRunning: false)
        #expect(prompt.clusters[timedOut]?.status == .notReminded)

        for id in [no, set, timedOut] {
            #expect(scheduled(prompt.answer(id, remind: true, at: at(400))) == [id], "Remind me for \(id)")
            prompt.scheduled(id, result: .scheduled(method: .notification, requestID: id), at: at(401))
            #expect(prompt.clusters[id]?.isScheduled == true)
        }
    }

    @Test("A reminder row's bar keeps the displays' scale: an hour for the drone, four hours beyond an hour")
    func reminderRuler() {
        #expect(LongCooldownCluster(kind: .drone, end: at(3000), status: .notReminded).rulerSeconds == 3600)
        #expect(LongCooldownCluster(kind: .portal, end: at(200), status: .notReminded).rulerSeconds
                == TimeInterval(CountdownScale.seconds))
        #expect(LongCooldownCluster(kind: .burnout, end: at(3000), status: .notReminded).rulerSeconds == 14_400,
                "a burnout can last four hours")
        #expect(ReminderRuler.seconds(timeLeft: -5) == 3600, "an end already passed")
        #expect(ReminderRuler.seconds(timeLeft: 3600) == 3600)
        #expect(ReminderRuler.seconds(timeLeft: 3601) == 14_400)
        #expect(ReminderRuler.seconds(timeLeft: 20_000) == 14_400)
    }

    @Test("The next question waits for the answer to the last to be seen")
    func answerBeforeNextQuestion() throws {
        var prompt = LongCooldownPrompt()
        _ = prompt.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(0))
        _ = prompt.found(.portal, end: at(3100), mode: .ask, canAsk: true, at: at(1))
        let id = try #require(prompt.questionClusterID)
        _ = prompt.answer(id, remind: true, at: at(10))
        #expect(prompt.questionClusterID == nil, "not while the reminder is being scheduled")
        prompt.scheduled(id, result: .scheduled(method: .alarm, requestID: "A"), at: at(11))
        #expect(prompt.display(at: at(11))?.phase == .set)
        prompt.advance(to: at(15), islandRunning: false)
        #expect(prompt.display(at: at(15))?.kind == .portal)
    }

    @Test("An answer seen while busy waits for the Island; one never seen within a minute is dropped")
    func answerWaitsForIdle() throws {
        var prompt = LongCooldownPrompt()
        prompt.setBusy(true, at: at(0))
        let idEffects = prompt.found(.drone, end: at(3000), mode: .always, canAsk: true, at: at(0))
        let id = try #require(scheduled(idEffects).first)
        prompt.scheduled(id, result: .scheduled(method: .alarm, requestID: "A"), at: at(1))
        #expect(prompt.display(at: at(1)) == nil)
        prompt.setBusy(false, at: at(8))
        #expect(prompt.display(at: at(8))?.phase == .set)
        prompt.advance(to: at(12), islandRunning: false)
        #expect(prompt.display(at: at(12)) == nil)

        var late = LongCooldownPrompt()
        late.setBusy(true, at: at(0))
        let otherEffects = late.found(.drone, end: at(3000), mode: .always, canAsk: true, at: at(0))
        let other = try #require(scheduled(otherEffects).first)
        late.scheduled(other, result: .scheduled(method: .alarm, requestID: "A"), at: at(1))
        late.advance(to: at(61), islandRunning: false)
        late.setBusy(false, at: at(62))
        #expect(late.display(at: at(62)) == nil)
    }

    @Test("Stop ends every question unanswered, and keeps what was scheduled")
    func stop() throws {
        var prompt = LongCooldownPrompt()
        let setEffects = prompt.found(.drone, end: at(2000), mode: .always, canAsk: true, at: at(0))
        let set = try #require(scheduled(setEffects).first)
        prompt.scheduled(set, result: .scheduled(method: .alarm, requestID: "A"), at: at(0))
        _ = prompt.found(.drone, end: at(3000), mode: .ask, canAsk: true, at: at(1))
        _ = prompt.found(.portal, end: at(3100), mode: .ask, canAsk: true, at: at(2))
        prompt.stop()
        #expect(prompt.display(at: at(3)) == nil && prompt.questionClusterID == nil)
        #expect(prompt.clusters.all.map(\.status) == [.scheduled(method: .alarm, requestID: "A"), .notReminded, .notReminded])
    }

    @Test("The busy rules: a hack, the command, presentation and input phases, and gear other than watching")
    func snapshotBusy() {
        let session = CaptureSessionID(rawValue: 1)
        func snapshot(_ state: TrackingState, hackOver: Bool, gear: GearDropDisplay.State? = nil) -> GlyphDisplaySnapshot {
            GlyphDisplaySnapshot(
                captureSessionID: session, hackID: 1, revision: 1, liveness: .live, state: state,
                phaseSource: .none, acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 100,
                expectedSlotCount: nil, slots: [], currentSlotIndex: nil, inputSlotIndex: nil,
                slotCountConflict: false, isFrozen: false, provisionalGlyph: nil, provisionalExtensionCount: 0,
                outlook: .unavailable, calibrationSummary: "",
                gear: gear.map { GearDropDisplay(state: $0, hackID: 1) }, hackOver: hackOver)
        }
        #expect(snapshot(.presenting, hackOver: false).keepsIslandBusy(atUptime: 100, hackSignUptime: nil))
        #expect(snapshot(.command, hackOver: false).keepsIslandBusy(atUptime: 100, hackSignUptime: nil))
        #expect(snapshot(.input, hackOver: true).keepsIslandBusy(atUptime: 100, hackSignUptime: nil),
                "input even after a result")
        #expect(snapshot(.interrupted, hackOver: false).keepsIslandBusy(atUptime: 100, hackSignUptime: nil),
                "a hack the phase alone calls over")
        #expect(!snapshot(.completed, hackOver: true).keepsIslandBusy(atUptime: 100, hackSignUptime: nil))
        #expect(!snapshot(.inactive, hackOver: true).keepsIslandBusy(atUptime: 100, hackSignUptime: nil))
        for state: GearDropDisplay.State in [.waiting, .reading, .read, .partial, .unattached, .notRead] {
            #expect(snapshot(.inactive, hackOver: true, gear: state).keepsIslandBusy(atUptime: 100, hackSignUptime: nil),
                    "\(state)")
        }
        #expect(!snapshot(.inactive, hackOver: true, gear: .watching).keepsIslandBusy(atUptime: 100, hackSignUptime: nil))
    }

    @Test("A sign of a hack keeps the Island busy for five seconds when no phase was read, as under the floating window")
    func hackSignBusy() {
        // An iPhone 17 Pro, floating window open: the tracker
        // stayed inactive and hackOver true through a hack's command screen,
        // presentation and input, while the node array, a command notice and
        // the slot strip were seen.
        let idle = GlyphDisplaySnapshot(
            captureSessionID: CaptureSessionID(rawValue: 1), hackID: 0, revision: 1, liveness: .live, state: .inactive,
            phaseSource: .none, acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 100,
            expectedSlotCount: nil, slots: [], currentSlotIndex: nil, inputSlotIndex: nil,
            slotCountConflict: false, isFrozen: false, provisionalGlyph: nil, provisionalExtensionCount: 0,
            outlook: .unavailable, calibrationSummary: "", hackOver: true)
        #expect(idle.keepsIslandBusy(atUptime: 100, hackSignUptime: 100), "a sign on this frame")
        #expect(idle.keepsIslandBusy(atUptime: 104.9, hackSignUptime: 100), "within the hold")
        #expect(!idle.keepsIslandBusy(atUptime: 105, hackSignUptime: 100), "free once the hold has passed")
        #expect(!idle.keepsIslandBusy(atUptime: 100, hackSignUptime: nil), "no sign yet")
    }
}

/// The question's whole path in the presenter, with a scheduler that
/// answers at once: found, shown with one alert, answered, confirmed.
@MainActor
@Suite("Long cooldown presenter")
struct LongCooldownPresenterTests {
    private final class FakeScheduler: LongCooldownScheduling {
        var result = LongCooldownScheduleResult.scheduled(method: .alarm, requestID: "A")
        var asked: [String] = []
        func schedule(_ cluster: LongCooldownCluster) async -> LongCooldownScheduleResult {
            asked.append(cluster.id)
            return result
        }
    }

    private func droneState(endingIn seconds: Double) -> HackCountdownState {
        HackCountdownState(countdowns: [HackCountdown(kind: .drone, endTime: 100 + seconds, sourceTime: 100)],
                           revision: 1, asOf: 100, asOfUptime: ProcessInfo.processInfo.systemUptime)
    }

    @Test("Ask: the drone found after a hack waits for the Island, alerts once, and Remind me schedules it")
    func askFlow() async throws {
        let scheduler = FakeScheduler()
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .ask)
        presenter.scheduler = scheduler
        presenter.islandAvailable = true
        var updates: [(LongCooldownDisplay?, ActivityAlert?)] = []
        presenter.onActivity = { _, long, alert in updates.append((long, alert)) }
        presenter.setFrame(hackRunning: false, busy: true)
        // Found 20 s ago, past the drone's hold, as when the hack from the
        // moved drone has just ended.
        presenter.receive(droneState(endingIn: 1800), now: Date().addingTimeInterval(-20))
        #expect(updates.allSatisfy { $0.0 == nil }, "busy: no question yet")
        presenter.setFrame(hackRunning: false, busy: false)
        let asked = try #require(updates.last)
        #expect(asked.0?.phase == .asking && asked.1 == .longCooldownQuestion(kind: .drone))
        presenter.setFrame(hackRunning: true, busy: true)
        #expect(updates.last.map { $0.0 == nil && $0.1 == nil } == true, "hidden at once by a hack")
        presenter.setFrame(hackRunning: false, busy: false)
        #expect(updates.last.map { $0.0?.phase == .asking && $0.1 == nil } == true, "back without an alert")
        let id = try #require(updates.last?.0?.clusterID)
        await presenter.answer(id, remind: true)
        #expect(scheduler.asked == [id])
        #expect(updates.last?.0?.phase == .set && updates.last?.0?.method == .alarm)
        #expect(updates.filter { $0.1 != nil }.count == 1, "one alert in all")
        presenter.reset()
    }

    @Test("Ask: the drone found just now waits out its hold, with the Island free")
    func droneHold() {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .ask)
        presenter.islandAvailable = true
        var updates: [(LongCooldownDisplay?, ActivityAlert?)] = []
        presenter.onActivity = { _, long, alert in updates.append((long, alert)) }
        presenter.setFrame(hackRunning: false, busy: false)
        presenter.receive(droneState(endingIn: 1800))
        #expect(updates.allSatisfy { $0.0 == nil && $0.1 == nil }, "no question and no alert during the hold")
        presenter.reset()
    }

    @Test("Always remind: scheduled without a question; with reminders off nothing is scheduled")
    func alwaysFlow() async throws {
        let scheduler = FakeScheduler()
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .always)
        presenter.scheduler = scheduler
        var saved: [[LongCooldownCluster]] = []
        presenter.onClustersChanged = { saved.append($0) }
        presenter.setFrame(hackRunning: false, busy: false)
        presenter.receive(droneState(endingIn: 1800))
        for _ in 0..<100 where scheduler.asked.isEmpty || !(presenter.clusters.first?.isScheduled ?? false) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(scheduler.asked.count == 1)
        #expect(presenter.clusters.first?.isScheduled == true)
        #expect(saved.last?.first?.isScheduled == true, "saved for the list")
        presenter.reset()
        #expect(presenter.clusters.first?.isScheduled == true, "Stop keeps the reminder")

        let off = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: nil)
        let unused = FakeScheduler()
        off.scheduler = unused
        off.receive(droneState(endingIn: 1800))
        try await Task.sleep(for: .milliseconds(50))
        #expect(unused.asked.isEmpty && off.clusters.isEmpty)
        off.reset()
    }

    @Test("Without a Live Activity the answer goes to the floating window, never to the Island")
    func windowNotice() async throws {
        let scheduler = FakeScheduler()
        scheduler.result = .scheduled(method: .notification, requestID: "N")
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .always)
        presenter.scheduler = scheduler
        var island: [LongCooldownDisplay?] = []
        var window: [LongCooldownDisplay?] = []
        presenter.onActivity = { _, long, _ in island.append(long) }
        presenter.onWindowNotice = { window.append($0) }
        presenter.setFrame(hackRunning: false, busy: false)
        presenter.receive(droneState(endingIn: 1800))
        for _ in 0..<100 where window.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        let notice = try #require(window.last ?? nil)
        #expect(notice.phase == .set && notice.method == .notification)
        #expect(notice.windowNotice?.isEmpty == false)
        #expect(island.allSatisfy { $0 == nil }, "no Live Activity: nothing for the Island")
        presenter.reset()
        #expect(window.last.map { $0 == nil } == true, "Stop clears the window's line")

        let refused = LongCooldownDisplay(phase: .notSet, clusterID: "c", kind: .drone, count: 1,
                                          firstEnd: Date(), lastEnd: Date(), reason: .notAllowed)
        #expect(refused.windowNotice?.isEmpty == false)
        #expect(LongCooldownDisplay(phase: .asking, clusterID: "c", kind: .drone, count: 1,
                                    firstEnd: Date(), lastEnd: Date()).windowNotice == nil)
    }

    @Test("The Live Activity ending mid-question ends it unanswered, with no alert and nothing left for the window")
    func islandLost() async throws {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .ask)
        presenter.islandAvailable = true
        var alerts: [ActivityAlert] = []
        var window: [LongCooldownDisplay?] = []
        presenter.onActivity = { _, _, alert in if let alert { alerts.append(alert) } }
        presenter.onWindowNotice = { window.append($0) }
        // Found while busy: the question is open but not yet shown or alerted.
        presenter.setFrame(hackRunning: false, busy: true)
        presenter.receive(droneState(endingIn: 1800))
        #expect(presenter.clusters.first?.status == .asking)
        presenter.islandAvailable = false
        presenter.setFrame(hackRunning: false, busy: false)
        #expect(presenter.clusters.first?.status == .notReminded, "Remind me stays in the list")
        #expect(alerts.isEmpty, "no question alert without the Island")
        #expect(window.allSatisfy { $0 == nil }, "a question never goes to the window")
        presenter.reset()
    }

    @Test("A short cooldown's alert keeps the question back for ten seconds")
    func shortAlertFirst() async throws {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5, longCooldownMode: .ask)
        presenter.islandAvailable = true
        var updates: [(LongCooldownDisplay?, ActivityAlert?)] = []
        presenter.onActivity = { _, long, alert in updates.append((long, alert)) }
        presenter.setFrame(hackRunning: false, busy: false)
        // A portal whose reminder is due 0.1 s from now, then a long drone.
        let uptime = ProcessInfo.processInfo.systemUptime
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 105.1, sourceTime: 100)],
                                             revision: 1, asOf: 100, asOfUptime: uptime))
        for _ in 0..<100 where !updates.contains(where: { $0.1?.isShortCooldown == true }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 105.1, sourceTime: 100),
                                                          HackCountdown(kind: .drone, endTime: 1900, sourceTime: 100)],
                                             revision: 2, asOf: 100, asOfUptime: uptime))
        #expect(updates.contains { $0.1?.isShortCooldown == true })
        #expect(!updates.contains { $0.0 != nil }, "no question within ten seconds of the short alert")
        presenter.reset()
    }
}

@Suite("Reminder sound preview audio")
struct ReminderPreviewAudioTests {
    @Test("The preview claims the session unless it already plays over other audio, and releases only its own")
    func session() {
        #expect(ReminderPreviewAudio.claimsSession(category: .ambient, options: []), "Silent mode would mute it")
        #expect(ReminderPreviewAudio.claimsSession(category: .soloAmbient, options: []))
        #expect(ReminderPreviewAudio.claimsSession(category: .playback, options: []), "it would stop other audio")
        #expect(!ReminderPreviewAudio.claimsSession(category: .playback, options: [.mixWithOthers]),
                "the floating window's session")
        #expect(ReminderPreviewAudio.releasesSession(category: .playback, mode: .default))
        #expect(!ReminderPreviewAudio.releasesSession(category: .playback, mode: .moviePlayback),
                "the floating window opened meanwhile")
        #expect(!ReminderPreviewAudio.releasesSession(category: .ambient, mode: .default))
    }
}
