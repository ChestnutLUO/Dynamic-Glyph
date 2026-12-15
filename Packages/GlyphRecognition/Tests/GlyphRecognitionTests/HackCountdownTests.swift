import Foundation
import Testing
@testable import GlyphRecognition

@Suite("Hack countdowns")
struct HackCountdownTests {
    static func portal(_ seconds: Int, _ time: Double) -> CountdownRead {
        CountdownRead(kind: .portal, seconds: seconds, sourceTime: time)
    }

    static func drone(_ seconds: Int, _ time: Double) -> CountdownRead {
        CountdownRead(kind: .drone, seconds: seconds, sourceTime: time)
    }

    static func burnout(_ seconds: Int, _ time: Double) -> CountdownRead {
        CountdownRead(kind: .burnout, seconds: seconds, sourceTime: time)
    }

    @Test("One read gives nothing; two agreeing reads give one reading from the first; disagreeing reads give nothing")
    func confirmation() {
        var tracker = HackCountdownTracker()
        let step1 = tracker.accept(Self.portal(118, 100))
        #expect(step1 == nil)
        #expect(tracker.countdowns.isEmpty)
        let reading = tracker.accept(Self.portal(118, 100.4))
        #expect(reading == CountdownReading(kind: .portal, seconds: 118, sourceTime: 100))
        #expect(reading?.endTime == 218)
        #expect(tracker.countdowns == [HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)])

        var other = HackCountdownTracker()
        let step2 = other.accept(Self.portal(118, 100))
        #expect(step2 == nil)
        let step3 = other.accept(Self.portal(119, 100.4))
        #expect(step3 == nil, "another number")
        let step4 = other.accept(Self.portal(117, 100.8))
        #expect(step4 == nil)
        #expect(other.countdowns.isEmpty)
    }

    @Test("Two reads of one frame, or more than 3 s apart, are no agreement")
    func timing() {
        var tracker = HackCountdownTracker()
        let step5 = tracker.accept(Self.portal(91, 50))
        #expect(step5 == nil)
        let step6 = tracker.accept(Self.portal(91, 50.05))
        #expect(step6 == nil, "closer than 0.1 s")
        let step7 = tracker.accept(Self.portal(91, 50.1))
        #expect(step7?.sourceTime == 50, "the first read stays pending")
        var late = HackCountdownTracker()
        let step8 = late.accept(Self.portal(91, 50))
        #expect(step8 == nil)
        let step9 = late.accept(Self.portal(91, 53.5))
        #expect(step9 == nil, "too far apart: a new pending read")
        let step10 = late.accept(Self.portal(91, 54))
        #expect(step10?.sourceTime == 53.5)
    }

    @Test("Further reads of a confirmed message are the same reading, not another")
    func repeats() {
        var tracker = HackCountdownTracker()
        _ = tracker.accept(Self.portal(118, 100))
        let step11 = tracker.accept(Self.portal(118, 100.3))
        #expect(step11 != nil)
        let step12 = tracker.accept(Self.portal(118, 100.6))
        #expect(step12 == nil)
        let step13 = tracker.accept(Self.portal(118, 101.0))
        #expect(step13 == nil)
        #expect(tracker.countdowns.count == 1)
        let revision = tracker.revision
        let step14 = tracker.accept(Self.portal(118, 101.4))
        #expect(step14 == nil)
        #expect(tracker.revision == revision)
    }

    @Test("A reading ending within 2 s of a running portal countdown is that portal; 4 s apart is another")
    func merging() {
        var tracker = HackCountdownTracker()
        _ = tracker.accept(Self.portal(41, 309))
        _ = tracker.accept(Self.portal(41, 309.5))
        #expect(tracker.countdowns.map(\.endTime) == [350])
        // The same portal hacked again: ends 1 s later by rounding.
        _ = tracker.accept(Self.portal(31, 320))
        let step15 = tracker.accept(Self.portal(31, 320.3))
        #expect(step15 != nil, "the reading is still made")
        #expect(tracker.countdowns.map(\.endTime) == [350], "kept as it was")
        // Another portal, 4 s later.
        _ = tracker.accept(Self.portal(45, 309))
        _ = tracker.accept(Self.portal(45, 309.4))
        #expect(tracker.countdowns.map(\.endTime) == [350, 354])
        #expect(tracker.running(at: 340) == 2)
    }

    @Test("Countdowns end, the next one is the soonest, and a new clock forgets them")
    func expiry() {
        var tracker = HackCountdownTracker()
        for (seconds, time) in [(100, 10.0), (20, 30.0), (60, 40.0)] {
            _ = tracker.accept(Self.portal(seconds, time))
            _ = tracker.accept(Self.portal(seconds, time + 0.5))
        }
        #expect(tracker.countdowns.map(\.endTime) == [50, 100, 110])
        #expect(tracker.next(at: 45)?.endTime == 50)
        #expect(tracker.next(at: 50)?.endTime == 100, "a countdown is over at its end time")
        #expect(tracker.running(at: 105) == 1)
        #expect(tracker.next(at: 110) == nil)
        let step16 = tracker.expire(at: 60)
        #expect(step16)
        #expect(tracker.countdowns.map(\.endTime) == [100, 110])
        let step17 = tracker.expire(at: 60)
        #expect(!step17, "nothing more ended")
        let revision = tracker.revision
        tracker.reset()
        #expect(tracker.countdowns.isEmpty && tracker.revision == revision + 1)
        let step18 = tracker.accept(Self.portal(20, 30.6))
        #expect(step18 == nil, "pending reads are forgotten too")
    }

    @Test("At most eight: a ninth drops the one started longest ago")
    func cap() {
        var tracker = HackCountdownTracker()
        for index in 0..<9 {
            let time = Double(index * 10)
            _ = tracker.accept(Self.portal(200, time))
            _ = tracker.accept(Self.portal(200, time + 0.5))
        }
        #expect(tracker.countdowns.count == 8)
        #expect(tracker.countdowns.map(\.sourceTime) == [10, 20, 30, 40, 50, 60, 70, 80])
    }

    @Test("Drone reads agree across time; one drone countdown, replaced by a newer reading")
    func drone() {
        var tracker = HackCountdownTracker()
        let step19 = tracker.accept(Self.drone(3598, 10))
        #expect(step19 == nil)
        let reading = tracker.accept(Self.drone(3597, 11.2))
        #expect(reading == CountdownReading(kind: .drone, seconds: 3598, sourceTime: 10))
        #expect(reading?.isUnusual == false, "only portal readings are unusual")
        let step20 = tracker.accept(Self.drone(3552, 57))
        #expect(step20 == nil, "the same timer later")
        _ = tracker.accept(Self.portal(60, 20))
        _ = tracker.accept(Self.portal(60, 20.5))
        #expect(tracker.countdowns.map(\.kind) == [.portal, .drone])
        // The next drone hack.
        _ = tracker.accept(Self.drone(3599, 400))
        _ = tracker.accept(Self.drone(3598, 401))
        #expect(tracker.countdowns.filter { $0.kind == .drone }.map(\.endTime) == [3999])
        #expect(tracker.countdowns.count == 2, "the ended portal stays until expiry drops it")
        tracker.expire(at: 401)
        #expect(tracker.countdowns.map(\.kind) == [.drone])

        var disagreeing = HackCountdownTracker()
        _ = disagreeing.accept(Self.drone(3598, 10))
        let step21 = disagreeing.accept(Self.drone(3590, 11))
        #expect(step21 == nil, "7 s apart in end time")
        let step22 = disagreeing.accept(Self.drone(3589, 12))
        #expect(step22 != nil, "the later pair agrees")
    }

    @Test("A cooldown above 300 s is kept and marked unusual")
    func unusual() {
        var tracker = HackCountdownTracker()
        _ = tracker.accept(Self.portal(301, 0))
        let reading = tracker.accept(Self.portal(301, 0.5))
        #expect(reading?.isUnusual == true)
        #expect(tracker.countdowns.count == 1)
        _ = tracker.accept(Self.portal(300, 10))
        let step23 = tracker.accept(Self.portal(300, 10.5))
        #expect(step23?.isUnusual == false)
    }

    @Test("A burnout is confirmed as a portal's message is: the same time read twice, 0.1 to 3 s apart")
    func burnoutConfirmation() {
        var tracker = HackCountdownTracker()
        #expect(tracker.accept(Self.burnout(12_545, 83.85)) == nil)
        #expect(tracker.accept(Self.burnout(12_545, 83.90)) == nil, "closer than 0.1 s")
        let reading = tracker.accept(Self.burnout(12_545, 83.95))
        #expect(reading == CountdownReading(kind: .burnout, seconds: 12_545, sourceTime: 83.85))
        #expect(tracker.countdowns == [HackCountdown(kind: .burnout, endTime: 83.85 + 12_545, sourceTime: 83.85)])
        #expect(tracker.accept(Self.burnout(12_545, 85)) == nil, "the message read again is the same reading")

        var other = HackCountdownTracker()
        _ = other.accept(Self.burnout(12_545, 10))
        #expect(other.accept(Self.burnout(12_546, 10.5)) == nil, "another time")
        #expect(other.accept(Self.burnout(12_545, 14)) == nil, "too far apart")
        #expect(other.countdowns.isEmpty)
    }

    @Test("A burnout ending within 2 s of a running one is that portal again; burnouts and cooldowns never merge")
    func burnoutMerging() {
        var tracker = HackCountdownTracker()
        _ = tracker.accept(Self.burnout(12_545, 100))
        _ = tracker.accept(Self.burnout(12_545, 100.5))
        _ = tracker.accept(Self.burnout(12_444, 201))
        #expect(tracker.accept(Self.burnout(12_444, 201.5)) != nil, "a reading, though the same portal")
        #expect(tracker.countdowns.count == 1, "the second ends 0.5 s from the first: the same portal")
        _ = tracker.accept(Self.burnout(9_000, 300))
        _ = tracker.accept(Self.burnout(9_000, 300.5))
        #expect(tracker.countdowns.filter { $0.kind == .burnout }.count == 2, "another portal")
        // A portal cooldown that ends where a burnout does is still its own.
        _ = tracker.accept(Self.portal(120, 9_180))
        _ = tracker.accept(Self.portal(120, 9_180.5))
        #expect(tracker.countdowns.map(\.kind).sorted { $0.rawValue < $1.rawValue } == [.burnout, .burnout, .portal])
    }

    @Test("A burnout above four hours is kept and marked unusual; a drone never is")
    func burnoutUnusual() {
        var tracker = HackCountdownTracker()
        _ = tracker.accept(Self.burnout(14_401, 0))
        #expect(tracker.accept(Self.burnout(14_401, 0.5))?.isUnusual == true)
        _ = tracker.accept(Self.burnout(14_400, 10))
        #expect(tracker.accept(Self.burnout(14_400, 10.5))?.isUnusual == false)
        #expect(CountdownReading(kind: .drone, seconds: 3600, sourceTime: 0).isUnusual == false)
    }
}
