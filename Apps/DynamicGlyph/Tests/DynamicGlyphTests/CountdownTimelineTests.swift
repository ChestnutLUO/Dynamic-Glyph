import Foundation
import Testing
import GlyphRecognition

@Suite("Countdown timeline")
struct CountdownTimelineTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func state(_ countdowns: [HackCountdown], asOf: Double = 150, asOfUptime: Double = 5000,
                       revision: Int = 1) -> HackCountdownState {
        HackCountdownState(countdowns: countdowns, revision: revision, asOf: asOf, asOfUptime: asOfUptime)
    }

    @Test("An end on the frames' clock is placed on the wall clock through the uptime its frame arrived at")
    func wallTimeConversion() throws {
        // Ends at 218 on the frames' clock; frame 150 arrived at uptime 5000,
        // so the end is at uptime 5068, 67.5 s after uptime 5000.5.
        var timeline = CountdownTimeline()
        timeline.receive(state([HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)]),
                         nowUptime: 5000.5, now: now)
        let placed = try #require(timeline.placed.first)
        #expect(placed.kind == .portal)
        #expect(abs(placed.end.timeIntervalSince(now) - 67.5) < 1e-6)
    }

    @Test("A countdown keeps the end it was first placed at, while new ones are placed as they come")
    func stablePlacement() throws {
        let first = HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)
        var timeline = CountdownTimeline()
        timeline.receive(state([first]), nowUptime: 5000.5, now: now)
        let placedEnd = try #require(timeline.placed.first?.end)
        // Delivered again a second later with a few milliseconds of delay.
        let second = HackCountdown(kind: .drone, endTime: 190, sourceTime: 160)
        timeline.receive(state([second, first], asOf: 160, asOfUptime: 5010, revision: 2),
                         nowUptime: 5010.004, now: now.addingTimeInterval(9.5))
        #expect(timeline.placed.count == 2)
        #expect(timeline.placed.first { $0.kind == .portal }?.end == placedEnd)
        let drone = try #require(timeline.placed.first { $0.kind == .drone })
        #expect(abs(drone.end.timeIntervalSince(now) - (9.5 + 30 - 0.004)) < 1e-6)
        #expect(timeline.placed.map(\.end) == timeline.placed.map(\.end).sorted(), "nearest first")
        // A countdown missing from a delivery is gone.
        timeline.receive(state([second], asOf: 170, asOfUptime: 5020, revision: 3),
                         nowUptime: 5020, now: now.addingTimeInterval(19.5))
        #expect(timeline.placed.map(\.kind) == [.drone])
    }

    @Test("Two countdowns of one kind are told apart by when they were read and when they end")
    func identities() {
        let one = HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)
        let other = HackCountdown(kind: .portal, endTime: 260, sourceTime: 140)
        let drone = HackCountdown(kind: .drone, endTime: 218, sourceTime: 100)
        #expect(CountdownTimeline.id(of: one) == CountdownTimeline.id(of: one))
        #expect(Set([one, other, drone].map(CountdownTimeline.id(of:))).count == 3)
    }

    @Test("A countdown is dropped at its end, not before, and reset drops them all")
    func endsDropped() {
        var timeline = CountdownTimeline()
        timeline.receive(state([HackCountdown(kind: .drone, endTime: 160, sourceTime: 100),
                                HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)],
                               asOf: 150, asOfUptime: 5000),
                         nowUptime: 5000, now: now)
        #expect(timeline.placed.map(\.kind) == [.drone, .portal])
        let dropped = timeline.dropEnded(at: now.addingTimeInterval(5))
        #expect(!dropped)
        let droppedAtEnd = timeline.dropEnded(at: now.addingTimeInterval(10))
        #expect(droppedAtEnd)
        #expect(timeline.placed.map(\.kind) == [.portal])
        timeline.reset()
        #expect(timeline.placed.isEmpty)
    }
}
