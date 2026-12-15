/// Whether the capture being started was asked for by a long cooldown
/// reminder's Open Ingress, which switches to the game once screen sharing
/// has started.
///
/// One-shot: set only as a reminder's start asks for screen sharing, and
/// cleared as that capture starts, when the start is cancelled or fails, and
/// at Stop, so a sheet the player closed never makes a later Start of their
/// own jump to the game. Pure, so each transition can be tested.
struct IngressAfterStart: Equatable {
    private(set) var isArmed = false

    /// A start asks for screen sharing; only a reminder's opens the game
    /// after it.
    mutating func askedForSharing(byReminder: Bool) {
        isArmed = byReminder
    }

    /// Capture has started: whether to switch to the game now. True once.
    mutating func captureStarted() -> Bool {
        defer { isArmed = false }
        return isArmed
    }

    /// The start was cancelled or failed, or capture stopped.
    mutating func ended() {
        isArmed = false
    }
}
