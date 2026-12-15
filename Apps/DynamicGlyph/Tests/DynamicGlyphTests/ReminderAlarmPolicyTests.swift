import SwiftUI
import Testing

@Suite("Long cooldown alarm dismissal")
struct ReminderAlarmPolicyTests {
    typealias State = ReminderAlarmPolicy.State
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Only fixed alarms still scheduled for the future belong in either reminder list")
    func pending() {
        let later = now.addingTimeInterval(1)
        #expect(State.scheduled(later).pendingFire(at: now) == later)
        #expect(State.scheduled(now).pendingFire(at: now) == nil)
        #expect(State.scheduled(now.addingTimeInterval(-1)).pendingFire(at: now) == nil)
        #expect(State.alerting.pendingFire(at: now) == nil)
        #expect(State.other.pendingFire(at: now) == nil)
    }

    @Test("Open the app once per foreground visit, never on a background launch or a brief interruption")
    func foreground() {
        var policy = ReminderAlarmPolicy()
        let phases: [ScenePhase] = [.background, .inactive, .active, .active, .inactive, .active,
                                    .inactive, .background, .inactive, .active]
        let openings = phases.map { policy.openedApp($0) }
        #expect(openings == [false, false, true, false, false, false, false, false, false, true])
        var coldLaunch = ReminderAlarmPolicy()
        let opened = coldLaunch.openedApp(.active)
        #expect(opened)
    }

    @Test("Opening covers ringing alarms and leftover alert UI, never a scheduled alarm or another state")
    func cleanup() {
        let ringing = UUID(), alsoRinging = UUID(), leftover = UUID(), future = UUID(), due = UUID(), other = UUID()
        let alarms: [UUID: State] = [ringing: .alerting, alsoRinging: .alerting, future: .scheduled(now.addingTimeInterval(1)),
                                     due: .scheduled(now), other: .other]
        let ids = ReminderAlarmPolicy.alertsToEnd(onOpen: alarms, visible: [ringing, leftover, future, due, other])
        #expect(ids == [ringing, alsoRinging, leftover])
        #expect(ReminderAlarmPolicy.alertsToEnd(onOpen: [:], visible: [leftover]) == [leftover])
        #expect(ReminderAlarmPolicy.alertsToEnd(onOpen: [:], visible: []).isEmpty)
    }
}
