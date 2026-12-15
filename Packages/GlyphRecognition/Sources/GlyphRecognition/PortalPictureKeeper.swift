/// The `lazyPortalLevel` cut's memory of the portal screen. Without the cut
/// the text lane reads a portal screen about every 0.2 s for as long as it
/// shows, two accurate Vision requests a read, and the screen keeps analysis
/// at the full pace, though most screens are followed by no hack. With it,
/// nothing is read on the screen. The caller keeps pictures of what the
/// reader reads (`PortalScreenReader.picture(of:sourceTime:)` holds the label
/// columns and the badge), and only when a hack starts are they read, when
/// the lane has nothing else to do.
///
/// Clock-free and pixel-free, like `PortalReadLimiter`: the caller reports
/// each analysed look, portal screen or not, each hack start, and each read
/// it ran, and asks what to read next. `Picture` is whatever the caller
/// keeps; the tests keep plain values.
///
/// - A visit is one portal screen: from its first look until it has been
///   gone longer than the observer's same-screen window or shows another
///   faction. A new visit forgets the last one's pictures.
/// - A look is steady once the reader's regions have held still, every cell
///   of their grids within `steadyTolerance` of the first look of the run,
///   for `steadySpan`. The newest steady picture is taken again every
///   `refreshInterval`, so it stays as recent as a read the lane would have
///   taken. A steady look that no longer matches it is a new steady picture;
///   the one before it is kept as the other picture.
/// - Until the visit has a steady look, the latest changing looks are kept,
///   at most every `fallbackInterval`: a hack started while the screen was
///   still fading in.
/// - At most `maximumPictures` pictures per visit.
/// - Unclaimed pictures are dropped: by a new visit; by `brightLooksToDrop`
///   bright looks in a row (the day map); when no sign of a hack has
///   followed within `hackSignWindow` of the screen's last look; at the
///   observer's attach window in any case; and on `reset()`.
/// - A hack start claims the visit's pictures. They are read newest first.
///   A steady picture read once is enough, as the lane's reads of a screen
///   that holds still are all the same read. Pictures taken while it faded in
///   are read until one decides the level (`PortalReadLimiter.decidesLevel`)
///   or each has been read; the caller then combines them through the
///   observer, which keeps the fullest, as it does with the lane's reads. A
///   failed read moves on to the other picture, and then retries, up to
///   `maximumReads` reads.
public struct PortalPictureKeeper<Picture> {
    public struct Policy: Sendable, Equatable {
        /// Grey levels any cell of the regions' grids may move from the run's
        /// first look while the screen counts as holding still.
        public var steadyTolerance = 12
        /// How long the regions hold still before a look is steady.
        public var steadySpan = 0.3
        /// A steady picture older than this is taken again.
        public var refreshInterval = 1.0
        /// While nothing steady is kept, a changing look is kept at most
        /// this often: the lane's portal cadence.
        public var fallbackInterval = 0.2
        public var maximumPictures = 2
        /// The observer's: a visit's screen gone longer than this is gone.
        public var sameScreen = 1.5
        /// Analysed looks in a row without a portal screen after which a
        /// portal look starts a new visit, however soon: another screen came
        /// between (the night map, a menu), and the screen after it may be
        /// another portal of the same faction. Fewer are taken for the
        /// portal check missing the screen it is on.
        public var otherLooksForNewVisit = 2
        /// After the screen's last look, a sign of a hack (the node array
        /// fitted, the slot strip, the input countdown, a command notice, a
        /// phase) must come within this, or the pictures are dropped. A hack
        /// starts 1.5 to 4 s after its portal screen (PL0, Docs/PORTAL_LEVEL.md);
        /// replays found its first sign up to 2.6 s after it.
        public var hackSignWindow = 4.0
        /// Bright looks in a row, the day map, that drop the pictures.
        public var brightLooksToDrop = 2
        /// The observer's: never kept longer than this after the screen's
        /// last look, nor read for a hack that starts later.
        public var attachWindow = 10.0
        public var maximumReads = 3
        /// Claims waiting for their reads; a further one drops the oldest.
        public var maximumClaims = 2

        public init(observer: PortalLevelObserver.Policy = PortalLevelObserver.Policy()) {
            sameScreen = observer.sameScreen
            attachWindow = observer.attachWindow
        }
    }

    /// A kept picture: what the caller gave, when its frame was shown, and
    /// whether the screen held still then.
    public struct Kept {
        public let picture: Picture
        public let time: Double
        public let steady: Bool
        let signature: [StillSignature]?
    }

    /// A read to run: claim `hackID`'s picture `index`.
    public struct Read {
        public let hackID: Int
        public let index: Int
        public let picture: Picture
    }

    fileprivate struct Visit {
        let faction: PortalFaction
        var lastSeen: Double
        var run: (anchor: [StillSignature], since: Double)?
        var pictures: [Kept] = []
        var hackSign = false
        var brightLooks = 0
        /// Analysed looks without a portal screen since `lastSeen`.
        var otherLooks = 0
    }

    fileprivate struct Claim {
        let hackID: Int
        /// Oldest first.
        let pictures: [Kept]
        /// Picture indices, newest first.
        let order: [Int]
        var reads: [Int: PortalScreenEvidence] = [:]
        var attempts = 0
        var cursor = 0
        var inFlight: Int?
        var done = false
    }

    /// Frame times jitter by a millisecond or two: spans compare with the
    /// text schedule's tolerance.
    static var jitter: Double { 0.002 }
    public let policy: Policy
    private var visit: Visit?
    private var claims: [Claim] = []

    public init(policy: Policy = Policy()) { self.policy = policy }

    /// The grid laid over a region `width` by `height`: cells of about 16
    /// pixels, so that one level label covers whole cells.
    public static func grid(width: Int, height: Int) -> (columns: Int, rows: Int) {
        (max(1, width / 16), max(1, height / 16))
    }

    /// The largest cell difference between two looks' grids, region by
    /// region; nil when they don't compare (another size or grid).
    public static func difference(_ a: [StillSignature], _ b: [StillSignature]) -> Int? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        var largest = 0
        for (first, second) in zip(a, b) {
            guard let difference = first.maximumDifference(from: second) else { return nil }
            largest = max(largest, difference)
        }
        return largest
    }

    private func holdsStill(_ a: [StillSignature]?, _ b: [StillSignature]?) -> Bool {
        guard let a, let b, let difference = Self.difference(a, b) else { return false }
        return difference <= policy.steadyTolerance
    }

    /// The pictures the current visit keeps, oldest first.
    public var kept: [Kept] { visit?.pictures ?? [] }
    /// Every picture held, kept or claimed.
    public var heldPictures: [Picture] { kept.map(\.picture) + claims.flatMap { $0.pictures.map(\.picture) } }

    /// An analysed look the portal check found a screen of `faction` on.
    /// `signature` is the grids over the reader's regions in this frame;
    /// `take` makes the picture, and is called only when one is kept.
    public mutating func portalLook(at time: Double, faction: PortalFaction, signature: [StillSignature]?,
                                    take: () -> Picture?) {
        guard time.isFinite else { visit = nil; return }
        if let current = visit, current.faction != faction || time < current.lastSeen
            || time - current.lastSeen > policy.sameScreen || current.otherLooks >= policy.otherLooksForNewVisit {
            visit = nil
        }
        var current = visit ?? Visit(faction: faction, lastSeen: time)
        current.lastSeen = time
        current.hackSign = false
        current.brightLooks = 0
        current.otherLooks = 0
        if let signature, let run = current.run, holdsStill(signature, run.anchor) {
            // The run goes on.
        } else {
            current.run = signature.map { ($0, time) }
        }
        let steady = signature != nil && current.run.map { time - $0.since >= policy.steadySpan - Self.jitter } == true
        if steady {
            if let newest = current.pictures.last, newest.steady, holdsStill(signature, newest.signature) {
                if time - newest.time >= policy.refreshInterval - Self.jitter, let picture = take() {
                    current.pictures[current.pictures.count - 1] = Kept(picture: picture, time: time, steady: true,
                                                                        signature: signature)
                }
            } else if let picture = take() {
                current.pictures.removeAll { !$0.steady }
                current.pictures.append(Kept(picture: picture, time: time, steady: true, signature: signature))
            }
        } else if !current.pictures.contains(where: \.steady),
                  current.pictures.last.map({ time - $0.time >= policy.fallbackInterval - Self.jitter }) ?? true,
                  let picture = take() {
            current.pictures.append(Kept(picture: picture, time: time, steady: false, signature: signature))
        }
        if current.pictures.count > policy.maximumPictures {
            current.pictures.removeFirst(current.pictures.count - policy.maximumPictures)
        }
        visit = current
    }

    /// An analysed look with no portal screen. `hackSign`: the look showed
    /// a hack under way or about to start. `bright`: the luma gate found no
    /// candidate, as on the day map.
    public mutating func otherLook(at time: Double, hackSign: Bool, bright: Bool) {
        guard var current = visit else { return }
        if hackSign { current.hackSign = true }
        current.brightLooks = bright ? current.brightLooks + 1 : 0
        current.otherLooks += 1
        visit = current
        guard current.brightLooks < policy.brightLooksToDrop else { visit = nil; return }
        expire(at: time)
    }

    /// Drops the visit's pictures when they may no longer be claimed at
    /// `time`. A clock that went back drops them too.
    private mutating func expire(at time: Double) {
        guard let current = visit else { return }
        let age = time - current.lastSeen
        if !time.isFinite || age < 0 || age > policy.attachWindow || (!current.hackSign && age > policy.hackSignWindow) {
            visit = nil
        }
    }

    /// Continuity lost: the visit's pictures go. Claimed ones stay, as a
    /// hack's claimed screen does without the cut.
    public mutating func reset() { visit = nil }

    /// A hack started at `time`: it claims the visit's pictures, which the
    /// visit then no longer has. False when there were none to claim.
    @discardableResult
    public mutating func claim(hackID: Int, at time: Double) -> Bool {
        expire(at: time)
        defer { visit = nil }
        guard let pictures = visit?.pictures, !pictures.isEmpty else { return false }
        claims.removeAll { $0.hackID == hackID }
        claims.append(Claim(hackID: hackID, pictures: pictures, order: Array(pictures.indices.reversed())))
        if claims.count > policy.maximumClaims { claims.removeFirst(claims.count - policy.maximumClaims) }
        return true
    }

    /// Whether `hackID` holds a claim, read or not.
    public func hasClaim(_ hackID: Int) -> Bool { claims.contains { $0.hackID == hackID } }

    /// Whether `hackID`'s claim needs no more reads.
    public func isDone(_ hackID: Int) -> Bool { claims.first { $0.hackID == hackID }?.done == true }

    /// The read to run next, if any: the oldest claim's, one at a time.
    public func nextRead() -> Read? {
        guard !claims.contains(where: { $0.inFlight != nil }),
              let claim = claims.first(where: { !$0.done }) else { return nil }
        let index = claim.order[claim.cursor % claim.order.count]
        return Read(hackID: claim.hackID, index: index, picture: claim.pictures[index].picture)
    }

    /// The caller started `read`.
    public mutating func started(_ read: Read) {
        guard let position = claims.firstIndex(where: { $0.hackID == read.hackID }), !claims[position].done,
              claims[position].inFlight == nil else { return }
        claims[position].inFlight = read.index
        claims[position].attempts += 1
    }

    /// `read` finished with `evidence`, or failed with nil.
    public mutating func finished(_ read: Read, evidence: PortalScreenEvidence?) {
        guard let position = claims.firstIndex(where: { $0.hackID == read.hackID }),
              claims[position].inFlight == read.index else { return }
        var claim = claims[position]
        claim.inFlight = nil
        if let evidence { claim.reads[read.index] = evidence }
        claim.done = claim.attempts >= policy.maximumReads || claim.reads.count == claim.pictures.count
            || (claim.pictures.last?.steady == true && !claim.reads.isEmpty)
            || claim.reads.values.contains(where: PortalReadLimiter.decidesLevel)
        if !claim.done {
            // On to the next picture without a read; after the last, back
            // to the first.
            repeat { claim.cursor += 1 } while claim.reads[claim.order[claim.cursor % claim.order.count]] != nil
        }
        claims[position] = claim
    }

    /// A finished claim's reads, oldest first, and the claim forgotten; nil
    /// while reads are still due or when `hackID` holds none.
    public mutating func resolve(_ hackID: Int) -> [PortalScreenEvidence]? {
        guard isDone(hackID) else { return nil }
        return abandon(hackID)
    }

    /// The claim's reads so far, oldest first, and the claim forgotten,
    /// whether or not more were due; nil when `hackID` holds none.
    @discardableResult
    public mutating func abandon(_ hackID: Int) -> [PortalScreenEvidence]? {
        guard let position = claims.firstIndex(where: { $0.hackID == hackID }) else { return nil }
        let claim = claims.remove(at: position)
        return claim.reads.values.sorted { $0.sourceTime < $1.sourceTime }
    }
}

extension PortalPictureKeeper: Sendable where Picture: Sendable {}
extension PortalPictureKeeper.Kept: Sendable where Picture: Sendable {}
extension PortalPictureKeeper.Read: Sendable where Picture: Sendable {}
extension PortalPictureKeeper.Visit: Sendable where Picture: Sendable {}
extension PortalPictureKeeper.Claim: Sendable where Picture: Sendable {}
