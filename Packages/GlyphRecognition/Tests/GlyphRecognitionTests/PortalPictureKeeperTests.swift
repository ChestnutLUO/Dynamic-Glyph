import Testing
@testable import GlyphRecognition

@Suite("The lazy portal level's pictures: kept, dropped, claimed and read")
struct PortalPictureKeeperTests {
    typealias Keeper = PortalPictureKeeper<String>

    /// One region's grid, every cell `value`.
    static func signature(_ value: UInt8) -> [StillSignature] {
        [StillSignature(columns: 2, rows: 2, width: 32, height: 32, frameWidth: 600, frameHeight: 1300) { _, left, right in
            Int(value) * (right - left)
        }!]
    }

    static func evidence(_ time: Double, resonators: [Int], badge: Double? = nil) -> PortalScreenEvidence {
        PortalScreenEvidence(sourceTime: time, resonators: resonators, unreadSlots: 0, badgeHue: badge,
                             faction: .resistance)
    }

    /// Looks every 0.05 s from `start` to `end` of one unchanging screen,
    /// keeping pictures named after their time.
    static func look(_ keeper: inout Keeper, from start: Double, to end: Double, value: UInt8 = 100,
                     faction: PortalFaction = .resistance, taken: inout [Double]) {
        for step in 0...Int(((end - start) / 0.05).rounded()) {
            let now = start + Double(step) * 0.05
            keeper.portalLook(at: now, faction: faction, signature: signature(value)) {
                taken.append(now); return String(format: "%.2f", now)
            }
        }
    }

    @Test("A screen fading in keeps its latest looks; once steady, one picture replaces them and is renewed")
    func steadyAndFallback() {
        var keeper = Keeper()
        var taken: [Double] = []
        // Fading in: each look differs from the last by more than the tolerance.
        for (step, time) in stride(from: 0.0, through: 0.5, by: 0.05).enumerated() {
            keeper.portalLook(at: time, faction: .resistance, signature: Self.signature(UInt8(20 * step))) {
                taken.append(time); return "fade \(time)"
            }
        }
        // Kept at most every 0.2 s, and only the last two.
        #expect(taken.count == 3)
        #expect(keeper.kept.count == 2 && keeper.kept.allSatisfy { !$0.steady })
        // Holding still from 0.55 s: steady 0.3 s later.
        Self.look(&keeper, from: 0.55, to: 0.8, value: 230, taken: &taken)
        #expect(keeper.kept.count == 2 && keeper.kept.allSatisfy { !$0.steady })
        Self.look(&keeper, from: 0.85, to: 0.85, value: 230, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["0.85"])
        #expect(keeper.kept.first?.steady == true)
        // Renewed once a second while it holds still, never more often.
        Self.look(&keeper, from: 0.9, to: 2.0, value: 230, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["1.85"])
        // A steady change keeps the picture before it as the other one.
        Self.look(&keeper, from: 2.05, to: 2.5, value: 160, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["1.85", "2.35"])
        #expect(keeper.kept.allSatisfy { $0.steady })
    }

    @Test("Another faction or a screen gone longer than the observer's window starts a new visit")
    func visitBoundaries() {
        var keeper = Keeper()
        var taken: [Double] = []
        Self.look(&keeper, from: 0, to: 0.5, taken: &taken)
        #expect(keeper.kept.count == 1)
        Self.look(&keeper, from: 0.55, to: 0.55, faction: .enlightened, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["0.55"] && keeper.kept.first?.steady == false)
        keeper = Keeper()
        Self.look(&keeper, from: 0, to: 0.5, taken: &taken)
        Self.look(&keeper, from: 2.1, to: 2.1, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["2.10"])
    }

    @Test("Portal looks after enough looks at another screen start a new visit; a missed look inside one screen does not")
    func otherScreenBetween() throws {
        let needed = Keeper.Policy().otherLooksForNewVisit
        var taken: [Double] = []
        var keeper = Keeper()
        // Screen A holds still from 0 s; the dark map from 0.55 s; screen B,
        // the same faction, 1 s after A's last look, for one look.
        Self.look(&keeper, from: 0, to: 0.5, value: 100, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["0.30"])
        for step in 0..<needed { keeper.otherLook(at: 0.55 + 0.05 * Double(step), hackSign: false, bright: false) }
        Self.look(&keeper, from: 1.5, to: 1.5, value: 200, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["1.50"] && keeper.kept.first?.steady == false, "\(keeper.kept)")
        keeper.otherLook(at: 1.6, hackSign: true, bright: false)
        let claimed = keeper.claim(hackID: 1, at: 1.8)
        #expect(claimed)
        // B's read fails every time: A's picture is never read.
        var pictures: [String] = []
        while let read = keeper.nextRead() {
            pictures.append(read.picture)
            keeper.started(read); keeper.finished(read, evidence: nil)
        }
        #expect(pictures == ["1.50", "1.50", "1.50"])
        let reads = keeper.resolve(1)
        #expect(reads == [])

        // Fewer looks than that in a row, inside one screen: the same visit,
        // the steady picture kept and the run going on.
        keeper = Keeper()
        Self.look(&keeper, from: 0, to: 0.5, value: 100, taken: &taken)
        for step in 0..<(needed - 1) { keeper.otherLook(at: 0.55 + 0.05 * Double(step), hackSign: false, bright: false) }
        Self.look(&keeper, from: 0.55 + 0.05 * Double(needed), to: 1.0, value: 100, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["0.30"] && keeper.kept.first?.steady == true, "\(keeper.kept)")
        Self.look(&keeper, from: 1.05, to: 1.3, value: 100, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["1.30"], "renewed a second after it was taken: \(keeper.kept)")
    }

    @Test("Unclaimed pictures go with the day map, without a hack sign in 4 s, after 10 s, and on a reset")
    func drops() {
        var taken: [Double] = []
        func visited() -> Keeper {
            var keeper = Keeper()
            Self.look(&keeper, from: 0, to: 0.5, taken: &taken)
            return keeper
        }
        var keeper = visited()
        keeper.otherLook(at: 0.75, hackSign: false, bright: true)
        #expect(!keeper.kept.isEmpty)
        keeper.otherLook(at: 1.0, hackSign: false, bright: true)
        #expect(keeper.kept.isEmpty)

        keeper = visited()
        keeper.otherLook(at: 4.5, hackSign: false, bright: false)
        #expect(!keeper.kept.isEmpty)
        keeper.otherLook(at: 4.55, hackSign: false, bright: false)
        #expect(keeper.kept.isEmpty)

        // A hack sign holds them up to the attach window.
        keeper = visited()
        keeper.otherLook(at: 1.0, hackSign: true, bright: false)
        keeper.otherLook(at: 10.5, hackSign: false, bright: false)
        #expect(!keeper.kept.isEmpty)
        keeper.otherLook(at: 10.55, hackSign: false, bright: false)
        #expect(keeper.kept.isEmpty)
        keeper = visited()
        keeper.otherLook(at: 1.0, hackSign: true, bright: false)
        let claimedLate = keeper.claim(hackID: 1, at: 10.6)
        #expect(!claimedLate)

        keeper = visited()
        keeper.otherLook(at: 0.4, hackSign: false, bright: false)
        #expect(keeper.kept.isEmpty)

        keeper = visited()
        keeper.reset()
        #expect(keeper.kept.isEmpty)
        let claimedAfterReset = keeper.claim(hackID: 1, at: 0.6)
        #expect(!claimedAfterReset)
    }

    @Test("A hack claims the visit's pictures; a steady one is read once")
    func steadyClaim() throws {
        var keeper = Keeper()
        var taken: [Double] = []
        Self.look(&keeper, from: 0, to: 0.5, taken: &taken)
        keeper.otherLook(at: 1.2, hackSign: true, bright: false)
        let claimed = keeper.claim(hackID: 3, at: 2.0)
        #expect(claimed)
        #expect(keeper.kept.isEmpty && keeper.hasClaim(3) && !keeper.isDone(3))
        let read = try #require(keeper.nextRead())
        #expect(read.hackID == 3 && read.picture == "0.30")
        keeper.started(read)
        #expect(keeper.nextRead() == nil)
        keeper.finished(read, evidence: Self.evidence(0.3, resonators: [6, 6]))
        #expect(keeper.isDone(3) && keeper.nextRead() == nil)
        let reads = keeper.resolve(3)
        #expect(reads == [Self.evidence(0.3, resonators: [6, 6])])
        #expect(!keeper.hasClaim(3))
        // The visit's pictures are used up: the next hack finds none.
        let claimedAgain = keeper.claim(hackID: 4, at: 2.5)
        #expect(!claimedAgain)
    }

    @Test("A failed read moves to the other picture, then retries, three reads at most")
    func failures() throws {
        var keeper = Keeper()
        var taken: [Double] = []
        Self.look(&keeper, from: 0, to: 0.5, value: 100, taken: &taken)
        Self.look(&keeper, from: 0.55, to: 1.0, value: 200, taken: &taken)
        #expect(keeper.kept.map(\.picture) == ["0.30", "0.85"])
        keeper.otherLook(at: 1.3, hackSign: true, bright: false)
        let claimed = keeper.claim(hackID: 1, at: 1.5)
        #expect(claimed)
        var read = try #require(keeper.nextRead())
        #expect(read.picture == "0.85")
        keeper.started(read); keeper.finished(read, evidence: nil)
        read = try #require(keeper.nextRead())
        #expect(read.picture == "0.30")
        keeper.started(read); keeper.finished(read, evidence: Self.evidence(0.3, resonators: [5]))
        let reads = keeper.resolve(1)
        #expect(reads == [Self.evidence(0.3, resonators: [5])])

        // Every read failing: three, newest, other, newest, then done.
        Self.look(&keeper, from: 2, to: 2.5, value: 100, taken: &taken)
        Self.look(&keeper, from: 2.55, to: 3.0, value: 200, taken: &taken)
        keeper.otherLook(at: 3.1, hackSign: true, bright: false)
        let claimedNext = keeper.claim(hackID: 2, at: 3.2)
        #expect(claimedNext)
        var pictures: [String] = []
        while let next = keeper.nextRead() {
            pictures.append(next.picture)
            keeper.started(next); keeper.finished(next, evidence: nil)
        }
        #expect(pictures == ["2.85", "2.30", "2.85"])
        let readsAfterFailures = keeper.resolve(2)
        #expect(readsAfterFailures == [])
    }

    @Test("Pictures of a screen still fading in are read until one decides the level")
    func fadingClaim() throws {
        var taken: [Double] = []
        func fading() -> Keeper {
            var keeper = Keeper()
            for (step, time) in stride(from: 0.0, through: 0.5, by: 0.05).enumerated() {
                keeper.portalLook(at: time, faction: .resistance, signature: Self.signature(UInt8(20 * step))) {
                    taken.append(time); return String(format: "%.2f", time)
                }
            }
            keeper.otherLook(at: 0.8, hackSign: true, bright: false)
            let claimed = keeper.claim(hackID: 1, at: 1.0)
            #expect(claimed)
            return keeper
        }
        var keeper = fading()
        var read = try #require(keeper.nextRead())
        #expect(read.picture == "0.40")
        keeper.started(read); keeper.finished(read, evidence: Self.evidence(0.4, resonators: [8, 8, 7]))
        read = try #require(keeper.nextRead())
        #expect(read.picture == "0.20")
        keeper.started(read); keeper.finished(read, evidence: Self.evidence(0.2, resonators: [8]))
        let reads = keeper.resolve(1)
        #expect(reads == [Self.evidence(0.2, resonators: [8]), Self.evidence(0.4, resonators: [8, 8, 7])])

        // Eight labels and an L8 badge decide it: no second read.
        keeper = fading()
        read = try #require(keeper.nextRead())
        keeper.started(read)
        keeper.finished(read, evidence: Self.evidence(0.4, resonators: Array(repeating: 8, count: 8), badge: 259))
        #expect(keeper.isDone(1) && keeper.nextRead() == nil)
    }

    @Test("A third waiting claim drops the oldest; a stale or foreign completion changes nothing")
    func claimsBound() throws {
        var keeper = Keeper()
        var taken: [Double] = []
        for hack in 1...3 {
            let start = Double(hack) * 20
            Self.look(&keeper, from: start, to: start + 0.5, taken: &taken)
            keeper.otherLook(at: start + 1, hackSign: true, bright: false)
            let claimed = keeper.claim(hackID: hack, at: start + 2)
            #expect(claimed)
        }
        #expect(!keeper.hasClaim(1) && keeper.hasClaim(2) && keeper.hasClaim(3))
        #expect(keeper.heldPictures.count == 2)
        let read = try #require(keeper.nextRead())
        #expect(read.hackID == 2)
        // Finished before it started, or for another picture: ignored.
        keeper.finished(read, evidence: Self.evidence(40.3, resonators: [4]))
        #expect(!keeper.isDone(2))
        keeper.started(read)
        keeper.finished(PortalPictureKeeper<String>.Read(hackID: 2, index: 5, picture: "x"),
                        evidence: Self.evidence(40.3, resonators: [4]))
        #expect(!keeper.isDone(2) && keeper.nextRead() == nil)
        let abandoned = keeper.abandon(2)
        #expect(abandoned == [])
        let resolved = keeper.resolve(2)
        #expect(resolved == nil)
    }

    @Test("The largest cell difference sees one cell's change that the mean hides")
    func maximumDifference() throws {
        let flat = try #require(StillSignature(columns: 10, rows: 10, width: 10, height: 10, frameWidth: 10,
                                               frameHeight: 10) { _, left, right in 50 * (right - left) })
        let oneCell = try #require(StillSignature(columns: 10, rows: 10, width: 10, height: 10, frameWidth: 10,
                                                  frameHeight: 10) { y, left, right in
            (left..<right).reduce(0) { $0 + (y == 4 && $1 == 7 ? 150 : 50) }
        })
        #expect(oneCell.meanDifference(from: flat) == 1.0)
        #expect(oneCell.maximumDifference(from: flat) == 100)
        let other = try #require(StillSignature(columns: 5, rows: 10, width: 10, height: 10, frameWidth: 10,
                                                frameHeight: 10) { _, left, right in 50 * (right - left) })
        #expect(oneCell.maximumDifference(from: other) == nil)
    }
}
