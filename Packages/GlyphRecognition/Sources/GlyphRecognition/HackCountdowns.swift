import Foundation

/// What a countdown waits for: a portal's cooldown, the drone's move timer,
/// or a burned-out portal's reset.
public enum CountdownKind: String, Sendable, Codable, CaseIterable {
    case portal
    case drone
    case burnout
}

/// One read of a countdown the game states: the seconds on screen and the
/// source time of the frame they were read from.
public struct CountdownRead: Equatable, Sendable {
    public var kind: CountdownKind
    public var seconds: Int
    public var sourceTime: Double

    public init(kind: CountdownKind, seconds: Int, sourceTime: Double) {
        self.kind = kind
        self.seconds = seconds
        self.sourceTime = sourceTime
    }
}

/// A countdown value two reads agreed on. Its seconds and source time are
/// the first of those reads, and its end time their sum.
public struct CountdownReading: Equatable, Sendable {
    public var kind: CountdownKind
    public var seconds: Int
    public var sourceTime: Double

    public init(kind: CountdownKind, seconds: Int, sourceTime: Double) {
        self.kind = kind
        self.seconds = seconds
        self.sourceTime = sourceTime
    }

    public var endTime: Double { sourceTime + Double(seconds) }
    /// A portal cooldown above five minutes: the game allows up to 999
    /// seconds in the message, but the cooldowns seen are 300 or less, so a
    /// longer one is kept and marked for the log. Likewise a burnout above
    /// four hours, the longest a portal stays burned out.
    public var isUnusual: Bool {
        switch kind {
        case .portal: return seconds > HackCountdownTracker.unusualSeconds
        case .burnout: return seconds > HackCountdownTracker.unusualBurnoutSeconds
        case .drone: return false
        }
    }
}

/// A countdown that is running, known by when it ends.
public struct HackCountdown: Equatable, Sendable {
    public var kind: CountdownKind
    public var endTime: Double
    /// The source time of the reading that started it.
    public var sourceTime: Double

    public init(kind: CountdownKind, endTime: Double, sourceTime: Double) {
        self.kind = kind
        self.endTime = endTime
        self.sourceTime = sourceTime
    }
}

/// The countdowns the game has stated, from reads of its portal cooldown
/// message and the drone's move timer. No guess: a countdown exists only
/// when two reads agreed on it.
///
/// - Portal: two reads of the same message with the same number, at least
///   0.1 s and at most 3 s apart (one message stays on screen about 2 s), make
///   a reading. A reading that ends within `portalTolerance` of a running
///   portal countdown is that countdown again (the same portal hacked again
///   while it cools down); otherwise it is another portal's.
/// - Burnout: as a portal, from the burnout message, among burnouts only.
///   The message states a fixed time, as the cooldown message does: it stayed
///   `03:29:05` for the 2.5 s it showed on the recording.
/// - Drone: two reads at least 0.1 s apart whose end times agree within
///   1.5 s (the timer counts down between them) make a reading. There is one
///   drone, so its countdown replaces the earlier one.
/// - At most `capacity` countdowns: a new one past that drops the one started
///   longest ago. Each is dropped when it ends.
public struct HackCountdownTracker: Sendable {
    /// Two portal readings whose end times are this close are one portal.
    /// The message states whole seconds (up to 1 s off) and a message written
    /// into a banner already up is first read at the next recheck (up to
    /// `CooldownBannerWatch.recheckInterval` late), so one portal's readings
    /// can end 2 s apart. On a long English recording they ended at most 1.5 s
    /// from the portal's first reading, and the closest two portals 3.5 s
    /// apart (399.3 and 402.8 s).
    public static let portalTolerance = 2.0
    public static let capacity = 8
    public static let unusualSeconds = 300
    public static let unusualBurnoutSeconds = 14_400
    /// Two reads closer than this are one frame read twice, not agreement.
    static let minimumGap = 0.1
    /// Two reads of one portal message are at most this far apart.
    static let portalWindow = 3.0
    /// Two drone reads agree when their end times are this close.
    static let droneAgreement = 1.5

    public private(set) var countdowns: [HackCountdown] = []
    /// Changes whenever `countdowns` changes.
    public private(set) var revision = 0
    private var pending: [CountdownKind: CountdownRead] = [:]
    /// The last reading of each kind and the time of its latest agreeing
    /// read: later reads of the same value are that reading again.
    private var confirmed: [CountdownKind: (reading: CountdownReading, lastRead: Double)] = [:]

    public init() {}

    /// The reading `read` completes, or nil while it waits for a second read
    /// or repeats one already made.
    public mutating func accept(_ read: CountdownRead) -> CountdownReading? {
        guard read.seconds > 0 else { return nil }
        if let last = confirmed[read.kind], agrees(read, withReading: last.reading, lastRead: last.lastRead) {
            confirmed[read.kind]?.lastRead = max(last.lastRead, read.sourceTime)
            return nil
        }
        guard let earlier = pending[read.kind], agrees(earlier, read) else {
            if let earlier = pending[read.kind], read.sourceTime >= earlier.sourceTime,
               read.sourceTime - earlier.sourceTime < Self.minimumGap, read.seconds == earlier.seconds {
                return nil
            }
            pending[read.kind] = read
            return nil
        }
        pending[read.kind] = nil
        let reading = CountdownReading(kind: earlier.kind, seconds: earlier.seconds, sourceTime: earlier.sourceTime)
        confirmed[read.kind] = (reading, read.sourceTime)
        add(reading)
        return reading
    }

    /// Drops the countdowns that ended by `time`; true when any did.
    @discardableResult
    public mutating func expire(at time: Double) -> Bool {
        let before = countdowns.count
        countdowns.removeAll { $0.endTime <= time }
        guard countdowns.count != before else { return false }
        revision += 1
        return true
    }

    /// The running countdown that ends first after `time`.
    public func next(at time: Double) -> HackCountdown? {
        countdowns.first { $0.endTime > time }
    }

    /// How many countdowns are running at `time`.
    public func running(at time: Double) -> Int {
        countdowns.reduce(0) { $0 + ($1.endTime > time ? 1 : 0) }
    }

    /// Forgets everything: the capture's clock started over.
    public mutating func reset() {
        let hadCountdowns = !countdowns.isEmpty
        countdowns = []
        pending = [:]
        confirmed = [:]
        if hadCountdowns { revision += 1 }
    }

    private func agrees(_ first: CountdownRead, _ second: CountdownRead) -> Bool {
        let gap = second.sourceTime - first.sourceTime
        guard gap >= Self.minimumGap else { return false }
        switch first.kind {
        case .portal, .burnout:
            return gap <= Self.portalWindow && first.seconds == second.seconds
        case .drone:
            let firstEnd = first.sourceTime + Double(first.seconds)
            let secondEnd = second.sourceTime + Double(second.seconds)
            return abs(firstEnd - secondEnd) <= Self.droneAgreement
        }
    }

    private func agrees(_ read: CountdownRead, withReading reading: CountdownReading, lastRead: Double) -> Bool {
        guard read.sourceTime >= reading.sourceTime else { return false }
        switch read.kind {
        case .portal, .burnout:
            return read.seconds == reading.seconds && read.sourceTime - lastRead <= Self.portalWindow
        case .drone:
            return abs(read.sourceTime + Double(read.seconds) - reading.endTime) <= Self.droneAgreement
        }
    }

    private mutating func add(_ reading: CountdownReading) {
        let countdown = HackCountdown(kind: reading.kind, endTime: reading.endTime, sourceTime: reading.sourceTime)
        switch reading.kind {
        case .portal, .burnout:
            if countdowns.contains(where: {
                $0.kind == reading.kind && abs($0.endTime - countdown.endTime) <= Self.portalTolerance
            }) { return }
        case .drone:
            countdowns.removeAll { $0.kind == .drone }
        }
        if countdowns.count >= Self.capacity, let oldest = countdowns.indices.min(by: {
            (countdowns[$0].sourceTime, countdowns[$0].endTime) < (countdowns[$1].sourceTime, countdowns[$1].endTime)
        }) {
            countdowns.remove(at: oldest)
        }
        let index = countdowns.firstIndex {
            ($0.endTime, $0.sourceTime) > (countdown.endTime, countdown.sourceTime)
        } ?? countdowns.count
        countdowns.insert(countdown, at: index)
        revision += 1
    }
}

/// The countdown model, as the logic set holds it: `HackCountdownTracker`
/// or its C++ twin.
public protocol HackCountdownTracking {
    var countdowns: [HackCountdown] { get }
    var revision: Int { get }
    mutating func accept(_ read: CountdownRead) -> CountdownReading?
    @discardableResult mutating func expire(at time: Double) -> Bool
    func next(at time: Double) -> HackCountdown?
    func running(at time: Double) -> Int
    mutating func reset()
}

extension HackCountdownTracker: HackCountdownTracking {}

extension HackCountdownTracking {
    /// Whether drone read `read` ends where the running drone countdown does,
    /// within the drone's agreement: the timer read again. `accept` gives no
    /// reading for such a read, and the drone view's reads stop there.
    public func runsDrone(endingWith read: CountdownRead) -> Bool {
        guard read.kind == .drone else { return false }
        let end = read.sourceTime + Double(read.seconds)
        return countdowns.contains {
            $0.kind == .drone && abs($0.endTime - end) <= HackCountdownTracker.droneAgreement
        }
    }
}
