import Foundation

/// How many reads a message banner gets. Pacing only, beside the engine as
/// the settle limiters are, so it has no C++ twin.
///
/// A banner seen again after more than `appearanceGap` without it is a new
/// appearance. The game writes each new message into a banner already on
/// screen ("Cooldown in 91s", 2 s later "Cooldown in 93s" for another
/// portal), and nothing cheaper than a read tells the two apart: a column
/// sample of the lettering changes as much from frame to frame as from one
/// number to another. So a message gets up to `readsPerMessage` reads at the
/// lane's pace until two agree, and then, while the banner stays, a read
/// every `recheckInterval` to find the next message. A read that differs
/// from the confirmed number starts a new message. Clear text that is no
/// cooldown ends the appearance's reads; `readsPerAppearance` bounds them.
///
/// Clear text with a digit that is no cooldown, such as a bounty counter or
/// a scanner message the detector took for a banner, may be a misread number
/// and is read again, but the same text read twice in a row ends the
/// appearance's reads. The text is kept when the banner goes and comes back,
/// so a reappearance whose first read repeats it gets that one read only.
public struct CooldownBannerWatch: Sendable {
    public static let appearanceGap = 0.5
    public static let readsPerMessage = 4
    public static let recheckInterval = 1.0
    public static let readsPerAppearance = 12

    private var lastSeen = -Double.infinity
    private var reads = 0
    private var messageReads = 0
    private var confirmed: Int?
    private var finished = false
    private var lastSubmit = -Double.infinity
    /// The last read's text when it was clear text with a digit and no
    /// cooldown; nil after any other read.
    private var repeatableText: String?

    public init() {}

    /// Whether this frame's banner, if `present`, should be read now.
    public mutating func wantsRead(present: Bool, at time: Double) -> Bool {
        guard present, time.isFinite else { return false }
        if time < lastSeen || time - lastSeen > Self.appearanceGap {
            let seen = time, text = repeatableText
            self = Self()
            lastSeen = seen
            repeatableText = text
        }
        lastSeen = time
        guard !finished, reads < Self.readsPerAppearance else { return false }
        if confirmed == nil, messageReads < Self.readsPerMessage { return true }
        return time < lastSubmit || time - lastSubmit >= Self.recheckInterval - 0.002
    }

    /// The lane took a read of this appearance.
    public mutating func didSubmit(at time: Double) {
        reads += 1
        messageReads += 1
        lastSubmit = time
    }

    /// A read gave `seconds` (nil: no cooldown in it); `confirms` when it
    /// made a reading with an earlier one.
    public mutating func didRead(seconds: Int?, confirms: Bool) {
        repeatableText = nil
        if confirms {
            confirmed = seconds
            messageReads = 0
        } else if let seconds, let number = confirmed, seconds != number {
            confirmed = nil
            messageReads = 1
        }
    }

    /// A read found clear text that is another message.
    public mutating func didReadOtherText() {
        repeatableText = nil
        finished = true
    }

    /// A read found clear text with a digit that is no cooldown, `text`
    /// normalized. It counts as no read, unless the previous read found the
    /// same text: then this appearance gets no more reads.
    public mutating func didReadTextWithDigits(_ text: String) {
        let repeated = text == repeatableText
        didRead(seconds: nil, confirms: false)
        repeatableText = text
        if repeated { finished = true }
    }

    public mutating func reset() { self = Self() }
}

/// When to read the drone view's move timer: whenever the drone view shows,
/// with or without a hack, so a move made without one gets its countdown as
/// well as one after a drone hack or a view opened mid-countdown. Pacing
/// only, as `CooldownBannerWatch`; the capture supplies two pixel facts per
/// look and each read's outcome.
///
/// A look gives whether the footer's label shows (`DroneFooterProbe.showsLabel`)
/// and which cells of the timer box hold pink (`DroneTimerProbe.pinkCells`).
/// An appearance is the label seen with gaps of at most `appearanceGap`. The
/// rules come from the replay study of the drone recording:
/// - An empty box, at most `emptyCells` cells on, holds no text: it is not
///   read, and reads stop there. The view drew no timer while MOVE was
///   enabled.
/// - The first read of an appearance also checks the footer's text. A
///   footer that is not the drone view's ends the appearance's reads.
/// - Nothing is read in an appearance's first `openingTime`: as the view
///   slid in, the box showed a stale `10:35` for 0.46 s before `0:00`, and
///   its last 0.3 s held still.
/// - A read needs the grid within `stableCells` of the previous look's, so a
///   box in motion is not read: the view sliding out read `9:07`.
/// - Reads are `readInterval` apart, and two agreeing ones make a reading
///   (`HackCountdownTracker`). The countdown stays on screen only about
///   1.25 s after a move, so the second read cannot wait a whole second.
/// - A read that makes a reading, or agrees with the one already running,
///   settles the appearance: no more reads.
/// - `0:00`, or `retriesBeforeStop` reads in a row without a value, stop
///   reads until the grid differs by more than `gateCells` cells from the
///   frame that stopped them. On the recording the box changed by 8 to 14
///   cells from `0:00` or empty to a countdown, and by 0 to 5 while it stayed
///   as it was, the map panning behind it or the countdown ticking.
public struct DroneViewWatch: Sendable {
    public static let appearanceGap = 1.0
    public static let openingTime = 1.0
    public static let readInterval = 0.5
    public static let emptyCells = 1
    public static let stableCells = 5
    public static let gateCells = 5
    public static let retriesBeforeStop = 3
    /// Seconds between looks while no appearance is open: the label's pixel
    /// check costs a little on every screen, so it skips frames until the
    /// label shows.
    public static let sightingInterval = 0.5
    /// A read that checks the footer and never returns, failed or thrown
    /// away, stops holding the next read back after this long.
    public static let footerPatience = 2.0

    /// What one look asks of the capture.
    public struct Look: Sendable, Equatable {
        /// Read the timer from this frame.
        public let reads: Bool
        /// The read also checks the footer's text.
        public let checksFooter: Bool
        /// A read is due within the next looks: the capture should look at
        /// its full pace, so that the stable look and the second read come
        /// while a countdown that just appeared is still on screen.
        public let wantsPace: Bool

        public static let none = Look(reads: false, checksFooter: false, wantsPace: false)
        static let waiting = Look(reads: false, checksFooter: false, wantsPace: true)
    }

    /// A finished read, as the caller judged it.
    public enum Outcome: Sendable, Equatable {
        /// A countdown, which `settles` when it made a reading or agrees with
        /// the drone countdown already running.
        case countdown(settles: Bool)
        /// The timer reads `0:00`: the drone may move.
        case ready
        /// No value: a misread, a mark beside the digits, other text.
        case noValue
    }

    private enum Footer: Sendable, Equatable {
        case unchecked
        case checking(since: Double)
        case drone
        case other
    }

    private struct Appearance: Sendable {
        let start: Double
        var lastSeen: Double
        var footer = Footer.unchecked
        var previous: UInt64?
        /// The frame whose read stopped reads; nil while reading.
        var reference: UInt64?
        var lastRead = -Double.infinity
        var lastReadCells: UInt64?
        var retries = 0
        var settled = false
    }

    private var appearance: Appearance?
    private var lastLook = -Double.infinity

    public init() {}

    /// Whether to read this frame's timer. `labelShown` and `cells` look at
    /// pixels and are asked only when needed, `cells` only when the label
    /// shows; nil cells (pixels that could not be read) read nothing.
    public mutating func look(at time: Double, labelShown: () -> Bool, cells: () -> UInt64?) -> Look {
        guard time.isFinite else { return .none }
        if time < lastLook { self = Self() }
        if appearance == nil, time - lastLook < Self.sightingInterval - 0.002 { return .none }
        lastLook = time
        guard labelShown() else {
            if let open = appearance, time - open.lastSeen > Self.appearanceGap { appearance = nil }
            return .none
        }
        if appearance.map({ time - $0.lastSeen > Self.appearanceGap }) ?? true {
            appearance = Appearance(start: time, lastSeen: time)
        }
        guard var open = appearance else { return .none }
        defer { appearance = open }
        open.lastSeen = time
        let found = cells()
        let previous = open.previous
        open.previous = found
        guard let found, open.footer != .other, !open.settled else { return .none }
        if let reference = open.reference {
            guard Self.differing(found, reference) > Self.gateCells else { return .none }
            open.reference = nil
            open.retries = 0
        }
        if found.nonzeroBitCount <= Self.emptyCells {
            open.reference = found
            return .none
        }
        if case .checking(let since) = open.footer {
            guard time - since >= Self.footerPatience || time < since else { return .waiting }
            open.footer = .unchecked
        }
        guard time - open.start >= Self.openingTime - 0.002,
              let previous, Self.differing(found, previous) <= Self.stableCells,
              time - open.lastRead >= Self.readInterval - 0.002 else { return .waiting }
        return Look(reads: true, checksFooter: open.footer == .unchecked, wantsPace: true)
    }

    /// The lane took the read this frame's look asked for.
    public mutating func didSubmit(at time: Double, checksFooter: Bool) {
        guard var open = appearance else { return }
        open.lastRead = time
        open.lastReadCells = open.previous
        if checksFooter { open.footer = .checking(since: time) }
        appearance = open
    }

    /// A read of the frame at `sourceTime` finished. `footer` is its footer
    /// check's verdict when it made one: false ends the appearance's reads.
    /// A read from before the open appearance changes nothing.
    public mutating func didRead(_ outcome: Outcome, footer: Bool?, sourceTime: Double) {
        guard var open = appearance, sourceTime >= open.start else { return }
        defer { appearance = open }
        if let footer { open.footer = footer ? .drone : .other }
        guard open.footer != .other else { return }
        switch outcome {
        case .countdown(let settles):
            open.retries = 0
            if settles { open.settled = true }
        case .ready:
            open.reference = open.lastReadCells ?? open.previous
            open.retries = 0
        case .noValue:
            open.retries += 1
            if open.retries >= Self.retriesBeforeStop {
                open.reference = open.lastReadCells ?? open.previous
                open.retries = 0
            }
        }
    }

    public mutating func reset() { self = Self() }

    static func differing(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }
}
