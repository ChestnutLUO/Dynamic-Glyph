import SwiftUI

/// Only opening the app acknowledges a ringing alarm. A background intent,
/// the alarm itself or a sheet over the app can all change the scene phase.
struct ReminderAlarmPolicy {
    private var waitingForOpen = true

    mutating func openedApp(_ phase: ScenePhase) -> Bool {
        if phase == .background { waitingForOpen = true }
        guard phase == .active, waitingForOpen else { return false }
        waitingForOpen = false
        return true
    }

    /// Long cooldowns use only fixed, one-shot alarms. The date alone
    /// cannot tell us that one has started ringing.
    enum State: Equatable {
        case scheduled(Date)
        case alerting
        case other

        func pendingFire(at now: Date) -> Date? {
            guard case .scheduled(let fire) = self, fire > now else { return nil }
            return fire
        }
    }

    /// An alert may still be visible after its alarm has gone from AlarmKit.
    /// Protect every alarm that is still scheduled, even at its fire time.
    static func alertsToEnd(onOpen alarms: [UUID: State], visible: Set<UUID>) -> Set<UUID> {
        let ringing = Set(alarms.compactMap { $0.value == .alerting ? $0.key : nil })
        return ringing.union(visible.subtracting(alarms.keys))
    }
}
