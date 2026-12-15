import Foundation
import Testing
import GlyphRecognition

@Suite("Next hack reminder schedule")
struct CountdownReminderPlanTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func portal(_ id: String, endsIn seconds: Double) -> PlacedCountdown {
        PlacedCountdown(id: id, kind: .portal, end: now.addingTimeInterval(seconds))
    }

    private func at(_ seconds: Double) -> Date { now.addingTimeInterval(seconds) }

    @Test("A portal countdown gets one reminder, lead seconds before it ends, and no second one")
    func oncePerCountdown() {
        var plan = CountdownReminderPlan()
        let countdown = portal("a", endsIn: 118)
        #expect(plan.update([countdown], lead: 5, at: now).isEmpty)
        #expect(plan.pending == ["a": CountdownReminderPlan.Reminder(countdownID: "a", fire: at(113), secondsBefore: 5)])
        #expect(plan.nextFire == at(113))
        #expect(plan.update([countdown], lead: 5, at: at(1)).isEmpty)
        // Its time came: due once, and never planned again, even with a
        // shorter lead that would fall later.
        let due = plan.update([countdown], lead: 5, at: at(113))
        #expect(due.map(\.countdownID) == ["a"])
        #expect(due.first?.secondsBefore == 5)
        #expect(plan.update([countdown], lead: 3, at: at(114)).isEmpty)
        #expect(plan.pending.isEmpty)
        #expect(plan.nextFire == nil)
    }

    @Test("A new lead replaces the waiting reminder")
    func leadChange() {
        var plan = CountdownReminderPlan()
        let countdown = portal("a", endsIn: 118)
        _ = plan.update([countdown], lead: 5, at: now)
        _ = plan.update([countdown], lead: 15, at: at(2))
        #expect(plan.pending["a"]?.fire == at(103))
        #expect(plan.pending["a"]?.secondsBefore == 15)
    }

    @Test("A countdown dropped or replaced takes its reminder with it")
    func cancelledOnDropAndReplacement() {
        var plan = CountdownReminderPlan()
        _ = plan.update([portal("a", endsIn: 118), portal("b", endsIn: 200)], lead: 5, at: now)
        #expect(Set(plan.pending.keys) == ["a", "b"])
        _ = plan.update([portal("b", endsIn: 200)], lead: 5, at: at(1))
        #expect(Set(plan.pending.keys) == ["b"])
        _ = plan.update([portal("c", endsIn: 150)], lead: 5, at: at(2))
        #expect(Set(plan.pending.keys) == ["c"])
        // Its time passes after the countdown went: nothing is due.
        #expect(plan.update([], lead: 5, at: at(146)).isEmpty)
        _ = plan.update([portal("d", endsIn: 300)], lead: 5, at: at(150))
        plan.removeAll()
        #expect(plan.pending.isEmpty)
    }

    @Test("The drone's countdown never alerts")
    func neverDrone() {
        var plan = CountdownReminderPlan()
        let drone = PlacedCountdown(id: "d", kind: .drone, end: at(300))
        #expect(plan.update([drone], lead: 5, at: now).isEmpty)
        #expect(plan.pending.isEmpty)
        #expect(plan.update([drone], lead: 5, at: at(295)).isEmpty)
    }

    @Test("No reminder after a countdown ends, nor when no more than the lead is left")
    func notAfterEndNorInsideLead() {
        var plan = CountdownReminderPlan()
        _ = plan.update([portal("a", endsIn: -1)], lead: 5, at: now)
        #expect(plan.pending.isEmpty)
        _ = plan.update([portal("b", endsIn: 4)], lead: 5, at: now)
        #expect(plan.pending.isEmpty)
        _ = plan.update([portal("c", endsIn: 5)], lead: 5, at: now)
        #expect(plan.pending.isEmpty)
        // A lead longer than the time left drops a reminder already waiting.
        _ = plan.update([portal("d", endsIn: 12)], lead: 5, at: now)
        #expect(plan.pending.keys.contains("d"))
        _ = plan.update([portal("d", endsIn: 12)], lead: 15, at: at(1))
        #expect(plan.pending.isEmpty)
    }

    @Test("With the setting off nothing waits, and a reminder whose time comes is not due")
    func settingOff() {
        var plan = CountdownReminderPlan()
        _ = plan.update([portal("a", endsIn: 118)], lead: 5, at: now)
        #expect(plan.update([portal("a", endsIn: 118)], lead: nil, at: at(1)).isEmpty)
        #expect(plan.pending.isEmpty)
        #expect(plan.update([portal("a", endsIn: 118)], lead: nil, at: at(113)).isEmpty)
    }

    @Test("Portal countdowns that end within three seconds of the first share its reminder")
    func sharedWithinReady() {
        var plan = CountdownReminderPlan()
        let countdowns = [portal("a", endsIn: 60), portal("b", endsIn: 62.5), portal("c", endsIn: 63.5),
                          portal("d", endsIn: 65)]
        _ = plan.update(countdowns, lead: 5, at: now)
        // b ends 2.5 s after a and shares; c, 3.5 s after, has its own, and
        // d, 1.5 s after c, shares c's.
        #expect(Set(plan.pending.keys) == ["a", "c"])
        #expect(plan.update(countdowns, lead: 5, at: at(55)).map(\.countdownID) == ["a"])
        // Once a's has gone, b still shares it rather than getting one.
        #expect(Set(plan.pending.keys) == ["c"])
        #expect(plan.update(countdowns, lead: 5, at: at(58.5)).map(\.countdownID) == ["c"])
        // After a ends b gets none of its own: its time has passed.
        #expect(plan.update(Array(countdowns.dropFirst()), lead: 5, at: at(60.1)).isEmpty)
        #expect(plan.pending.isEmpty)
    }

    @Test("A late update, as after a suspension, still alerts while the countdown runs, never after it ends")
    func lateUpdate() {
        var plan = CountdownReminderPlan()
        let countdown = portal("a", endsIn: 118)
        _ = plan.update([countdown], lead: 5, at: now)
        #expect(plan.update([countdown], lead: 5, at: at(116)).map(\.countdownID) == ["a"])
        var ended = CountdownReminderPlan()
        _ = ended.update([countdown], lead: 5, at: now)
        #expect(ended.update([], lead: 5, at: at(119)).isEmpty)
    }
}
