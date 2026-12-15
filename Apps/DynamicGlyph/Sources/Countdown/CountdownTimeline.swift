import Foundation
import GlyphRecognition

/// The countdowns the capture delivers, each placed on the wall clock once.
///
/// A countdown's end is on the frames' clock. `HackCountdownState.asOfUptime`
/// is when its `asOf` frame arrived on the uptime clock, so the end on the
/// uptime clock is `asOfUptime + (endTime − asOf)`, and on the wall clock it is
/// that much after now. The wall clock, not uptime: uptime stops while the
/// iPhone sleeps and the game's countdown does not, and the Live Activity's
/// timer and the reminder are both set in dates.
///
/// That is worked out the first time a countdown arrives and then kept.
/// Placing it again on each delivery would move its end by that delivery's
/// own delay, a few milliseconds each time, and the Live Activity would be
/// sent an update for nothing.
struct CountdownTimeline {
    /// The running countdowns, the nearest end first.
    private(set) var placed: [PlacedCountdown] = []

    /// A countdown's identity while it runs: its kind, and the source time of
    /// the reading that started it and its end, both on the frames' clock.
    static func id(of countdown: HackCountdown) -> String {
        func milliseconds(_ time: Double) -> Int { Int((time * 1000).rounded()) }
        return "\(countdown.kind.rawValue)-\(milliseconds(countdown.sourceTime))-\(milliseconds(countdown.endTime))"
    }

    /// Takes `state` as the countdowns that run now. One already placed
    /// keeps its end; one missing from `state` is gone.
    mutating func receive(_ state: HackCountdownState, nowUptime: Double, now: Date) {
        let known = Dictionary(placed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        placed = state.countdowns.map { countdown in
            let id = Self.id(of: countdown)
            if let kept = known[id] { return kept }
            let endUptime = state.asOfUptime + (countdown.endTime - state.asOf)
            return PlacedCountdown(id: id, kind: countdown.kind, end: now.addingTimeInterval(endUptime - nowUptime))
        }
        .sorted { $0.end < $1.end }
    }

    /// Drops the countdowns that ended by `date`; true when any did.
    @discardableResult
    mutating func dropEnded(at date: Date) -> Bool {
        let before = placed.count
        placed.removeAll { $0.end <= date }
        return placed.count != before
    }

    mutating func reset() { placed = [] }
}
