import Foundation
import Testing
@testable import GlyphRecognition

@Suite("Countdown display")
struct CountdownDisplayTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func placed(_ id: String, _ kind: CountdownKind, endsIn seconds: Double) -> PlacedCountdown {
        PlacedCountdown(id: id, kind: kind, end: start.addingTimeInterval(seconds))
    }

    @Test("Nothing running shows nothing")
    func none() {
        #expect(CountdownShown.first(in: [], at: start) == nil)
        #expect(WindowCountdown([], at: start) == nil)
        #expect(WindowCountdown(portalSeconds: [], droneSeconds: nil) == nil)
    }

    @Test("One countdown is shown with nothing else running")
    func one() throws {
        let shown = try #require(CountdownShown.first(in: [placed("a", .portal, endsIn: 118)], at: start))
        #expect(shown.kind == .portal)
        #expect(shown.end == start.addingTimeInterval(118))
        #expect(shown.othersRunning == 0)
    }

    @Test("Of several, the one that ends first is shown and the rest are counted, in any order")
    func several() throws {
        let list = [placed("a", .portal, endsIn: 200), placed("b", .portal, endsIn: 40),
                    placed("c", .portal, endsIn: 90)]
        let shown = try #require(CountdownShown.first(in: list, at: start))
        #expect(shown.end == start.addingTimeInterval(40))
        #expect(shown.othersRunning == 2)
    }

    @Test("A portal countdown is shown before the drone, even one that ends later, and the drone is not counted")
    func portalAndDrone() throws {
        let droneEndsFirst = try #require(CountdownShown.first(
            in: [placed("p", .portal, endsIn: 250), placed("d", .drone, endsIn: 30)], at: start))
        #expect(droneEndsFirst.kind == .portal)
        #expect(droneEndsFirst.end == start.addingTimeInterval(250))
        #expect(droneEndsFirst.othersRunning == 0)
        let portalEndsFirst = try #require(CountdownShown.first(
            in: [placed("d", .drone, endsIn: 30), placed("p", .portal, endsIn: 25),
                 placed("q", .portal, endsIn: 90)], at: start))
        #expect(portalEndsFirst.kind == .portal)
        #expect(portalEndsFirst.end == start.addingTimeInterval(25))
        #expect(portalEndsFirst.othersRunning == 1, "the other portal, not the drone")
        // Once no portal countdown runs, the drone is shown, alone.
        let droneAlone = try #require(CountdownShown.first(
            in: [placed("p", .portal, endsIn: 25), placed("d", .drone, endsIn: 3000)],
            at: start.addingTimeInterval(25)))
        #expect(droneAlone.kind == .drone)
        #expect(droneAlone.othersRunning == 0)
        #expect(CountdownKind.portal.symbolName != CountdownKind.drone.symbolName)
    }

    @Test("A countdown that has ended is neither shown nor counted")
    func expired() throws {
        let list = [placed("a", .portal, endsIn: 10), placed("b", .portal, endsIn: 60)]
        let later = start.addingTimeInterval(10)
        let shown = try #require(CountdownShown.first(in: list, at: later))
        #expect(shown.end == start.addingTimeInterval(60))
        #expect(shown.othersRunning == 0)
        #expect(CountdownShown.first(in: list, at: start.addingTimeInterval(61)) == nil)
    }

    @Test("The window's clock reads minutes and seconds, with hours only past an hour")
    func clockText() {
        #expect(WindowCountdown.clockText(5) == "0:05")
        #expect(WindowCountdown.clockText(118) == "1:58")
        #expect(WindowCountdown.clockText(999) == "16:39")
        #expect(WindowCountdown.clockText(3600) == "1:00:00")
        #expect(WindowCountdown.clockText(3723) == "1:02:03")
    }

    // MARK: - The five minute scale

    @Test("The scale is five minutes long whatever the cooldown: 150 s fills half, five minutes or more all")
    func scale() {
        #expect(CountdownScale.seconds == 300)
        #expect(CountdownScale.fraction(seconds: 0) == 0)
        #expect(CountdownScale.fraction(seconds: 150) == 0.5)
        #expect(CountdownScale.fraction(seconds: 300) == 1)
        #expect(CountdownScale.fraction(seconds: 301) == 1)
        #expect(CountdownScale.fraction(seconds: 999) == 1)
        #expect(CountdownScale.fraction(seconds: -4) == 0)
        // The Live Activity's bar drains over the same five minutes.
        let end = start.addingTimeInterval(118)
        #expect(CountdownScale.interval(endingAt: end) == end.addingTimeInterval(-300)...end)
    }

    @Test("An ended countdown is no longer counted")
    func endedIsDropped() throws {
        let list = [placed("a", .portal, endsIn: 10), placed("b", .portal, endsIn: 160)]
        let shown = try #require(WindowCountdown(list, at: start.addingTimeInterval(10)))
        #expect(shown.portalSeconds == [150])
        #expect(shown.othersRunning == 0)
        #expect(WindowCountdown(list, at: start.addingTimeInterval(160)) == nil)
    }

    @Test("Every running portal countdown is counted, nearest first, and the nearest is the clock")
    func portalsInOrder() throws {
        let list = [placed("a", .portal, endsIn: 200), placed("b", .portal, endsIn: 40),
                    placed("c", .portal, endsIn: 90.5), placed("d", .portal, endsIn: 420)]
        let shown = try #require(WindowCountdown(list, at: start))
        #expect(shown.portalSeconds == [40, 91, 200, 420])
        #expect(shown.clockKind == .portal)
        #expect(shown.clockSeconds == 40)
        #expect(shown.othersRunning == 3)
        #expect(shown.droneSeconds == nil && shown.isRunning)
        // Once the nearest ends, the next one is the clock.
        let later = try #require(WindowCountdown(list, at: start.addingTimeInterval(40.5)))
        #expect(later.clockSeconds == 50)
        #expect(later.othersRunning == 2)
    }

    @Test("The drone alone is the clock, and never alerts")
    func droneAlone() throws {
        let shown = try #require(WindowCountdown([placed("d", .drone, endsIn: 3563.4)], at: start))
        #expect(shown.portalSeconds.isEmpty)
        #expect(shown.clockKind == .drone)
        #expect(shown.clockSeconds == 3564)
        #expect(WindowCountdown.clockText(shown.clockSeconds) == "59:24")
        #expect(shown.othersRunning == 0)
        #expect(!shown.isAlert)
        #expect(try #require(WindowCountdown([placed("d", .drone, endsIn: 4)], at: start)).isAlert == false)
    }

    @Test("The drone's scale: an hour while long cooldowns are shown, five minutes otherwise")
    func droneScale() throws {
        let hour = try #require(WindowCountdown([placed("d", .drone, endsIn: 200)], at: start))
        #expect(hour.droneScaleSeconds == 3600 && hour.droneScaleParts == 12)
        let five = try #require(WindowCountdown([placed("d", .drone, endsIn: 200)], droneOnHourScale: false, at: start))
        #expect(five.droneScaleSeconds == 300 && five.droneScaleParts == 5)
        #expect(hour.renderKey != five.renderKey, "the window redraws when the scale changes")
        let island = try #require(IslandCountdown([placed("d", .drone, endsIn: 200)], ready: PortalReady(),
                                                  droneOnHourScale: false, at: start))
        #expect(!island.droneOnHourScale)
        #expect(CountdownKind.drone.isLong && !CountdownKind.portal.isLong)

        // Without a drone the scale means nothing: one form, so a change of
        // the setting changes neither the Live Activity nor the window.
        let portalIsland = try #require(IslandCountdown([placed("p", .portal, endsIn: 200)], ready: PortalReady(),
                                                        droneOnHourScale: false, at: start))
        #expect(portalIsland == IslandCountdown([placed("p", .portal, endsIn: 200)], ready: PortalReady(), at: start))
        let portalWindow = try #require(WindowCountdown([placed("p", .portal, endsIn: 200)], droneOnHourScale: false, at: start))
        #expect(portalWindow.renderKey == WindowCountdown([placed("p", .portal, endsIn: 200)], at: start)?.renderKey)
    }

    @Test("Beside portal countdowns the portals keep the clock, and the drone is not one of the others")
    func droneWithPortals() throws {
        let drone = placed("d", .drone, endsIn: 3000.7)
        let shown = try #require(WindowCountdown([drone, placed("p", .portal, endsIn: 118.3)], at: start))
        #expect(shown.portalSeconds == [119])
        #expect(shown.clockKind == .portal)
        #expect(shown.clockSeconds == 119)
        #expect(shown.othersRunning == 0)
        let seconds = try #require(shown.droneSeconds)
        let exact = Int(drone.end.timeIntervalSince(start).rounded(.up))
        #expect(abs(seconds - exact) <= 1, "drone \(seconds), exactly \(exact)")
        // Even when the drone ends first, the portal countdowns keep the clock.
        let droneFirst = try #require(WindowCountdown([placed("d", .drone, endsIn: 20),
                                                       placed("p", .portal, endsIn: 118)], at: start))
        #expect(droneFirst.clockKind == .portal)
        #expect(droneFirst.droneSeconds != nil)
    }

    @Test("The nearest portal countdown's last ten seconds are the alert")
    func alert() throws {
        #expect(WindowCountdown.alertSeconds == 10)
        for (seconds, alert) in [(11, false), (10, true), (3, true), (1, true)] {
            let shown = try #require(WindowCountdown(portalSeconds: [seconds, 200], droneSeconds: 3000))
            #expect(shown.isAlert == alert, "\(seconds) s")
        }
    }

    @Test("A portal countdown that has just ended is marked ready for three seconds: on, off, on")
    func ready() throws {
        let ended = [start]
        var phases: [Int?] = []
        for tenth in stride(from: 0, through: 40, by: 5) {
            let shown = WindowCountdown([], endedPortals: ended, at: start.addingTimeInterval(Double(tenth) / 10))
            phases.append(shown?.secondsReady)
            if let shown { #expect(!shown.isRunning) }
        }
        #expect(phases == [0, 0, 1, 1, 2, 2, nil, nil, nil], "\(phases)")
        let flashes = (0..<3).map { WindowCountdown(portalSeconds: [], droneSeconds: nil, secondsReady: $0)?.flashes }
        #expect(flashes == [true, false, true])
        #expect(WindowCountdown(portalSeconds: [], droneSeconds: nil, secondsReady: 3) == nil)
        // An end still to come is not ready.
        #expect(WindowCountdown([], endedPortals: [start.addingTimeInterval(5)], at: start) == nil)
        // Beside a running countdown it is counted from that clock's tick.
        let running = [placed("p", .portal, endsIn: 100.3)]
        let beside = try #require(WindowCountdown(running, endedPortals: [start.addingTimeInterval(-0.5)], at: start))
        #expect(beside.secondsReady == 0 && beside.portalSeconds == [101])
    }

    @Test("The window's countdown steps once a second, everything together, however the ends fall within the second")
    func oneStepASecond() {
        let list = [placed("a", .portal, endsIn: 40.3), placed("b", .portal, endsIn: 90.7),
                    placed("c", .portal, endsIn: 200.1), placed("d", .drone, endsIn: 3000.45)]
        // A portal that ended 0.2 s before the start, between two of the
        // clock's ticks.
        let ended = [start.addingTimeInterval(-0.2)]
        var keys: [String] = []
        // The render loop's 15 Hz tick, for ten seconds.
        for tick in 0..<150 {
            let key = WindowCountdown(list, endedPortals: ended, at: start.addingTimeInterval(Double(tick) / 15))?
                .renderKey ?? "-"
            if keys.last != key { keys.append(key) }
        }
        // The clock's countdown ends 0.3 s into a second, so it steps at
        // 0.3, 1.3, ... 9.3 s: ten steps after the first key.
        #expect(keys.count == 11, "\(keys)")
        // The ready mark alone steps once a second too, then goes.
        var readyKeys: [String] = []
        for tick in 0..<60 {
            let key = WindowCountdown([], endedPortals: ended, at: start.addingTimeInterval(Double(tick) / 15))?
                .renderKey ?? "-"
            if readyKeys.last != key { readyKeys.append(key) }
        }
        #expect(readyKeys.count == 4, "\(readyKeys)")
    }

    @Test("A portal countdown that left the list at its end ran out; one taken away early clears every ready mark")
    func endedPortals() {
        let a = placed("a", .portal, endsIn: 10), b = placed("b", .portal, endsIn: 60)
        let drone = placed("d", .drone, endsIn: 12)
        var ended = EndedPortals()
        // The list hears of the end a moment after it.
        ended.update(from: [a, b, drone], to: [b, drone], at: start.addingTimeInterval(10.05))
        #expect(ended.ends == [a.end])
        // Up to half a second early still counts as its end.
        let c = placed("c", .portal, endsIn: 11)
        ended.update(from: [b, c, drone], to: [b, drone], at: start.addingTimeInterval(10.6))
        #expect(ended.ends == [a.end, c.end])
        // The drone running out marks nothing: the flash is for portals.
        ended.update(from: [b, drone], to: [b], at: start.addingTimeInterval(12.1))
        #expect(ended.ends == [a.end, c.end])
        // Four seconds after an end no ready mark can come from it.
        ended.forget(at: start.addingTimeInterval(14.5))
        #expect(ended.ends == [c.end])
        ended.forget(at: start.addingTimeInterval(15))
        #expect(ended.ends.isEmpty)

        // The setting turned off, or capture stopped: the list empties long
        // before any end, and nothing is left to flash.
        var cleared = EndedPortals()
        cleared.update(from: [a], to: [], at: a.end)
        #expect(cleared.ends == [a.end])
        cleared.update(from: [b, drone], to: [], at: a.end.addingTimeInterval(1))
        #expect(cleared.ends.isEmpty)
        #expect(WindowCountdown([], endedPortals: cleared.ends, at: a.end.addingTimeInterval(1)) == nil)
    }

    // MARK: - The Live Activity

    @Test("The Live Activity shows the four nearest portal countdowns as bands, +N for the rest, and the drone apart")
    func islandBands() throws {
        let list = [placed("a", .portal, endsIn: 260), placed("b", .portal, endsIn: 42), placed("d", .drone, endsIn: 30),
                    placed("c", .portal, endsIn: 118), placed("e", .portal, endsIn: 70), placed("f", .portal, endsIn: 185),
                    placed("g", .portal, endsIn: 900)]
        let island = try #require(IslandCountdown(list, ready: PortalReady(), at: start))
        #expect(island.portalEnds == [42, 70, 118, 185].map { start.addingTimeInterval($0) })
        #expect(island.portalsBeyond == 2)
        #expect(island.droneEnd == start.addingTimeInterval(30))
        #expect(island.readyUntil == nil && !island.isAlert)
        let shown = try #require(island.shown)
        #expect(shown.kind == .portal && shown.end == start.addingTimeInterval(42))
        #expect(shown.othersRunning == 5, "the other portals, not the drone")
        #expect(shown == CountdownShown.first(in: list, at: start))

        let droneOnly = try #require(IslandCountdown([placed("d", .drone, endsIn: 3130)], ready: PortalReady(), at: start))
        #expect(droneOnly.portalEnds.isEmpty && droneOnly.portalsBeyond == 0)
        #expect(droneOnly.shown == CountdownShown(kind: .drone, end: start.addingTimeInterval(3130), othersRunning: 0))
        #expect(IslandCountdown([], ready: PortalReady(), at: start) == nil)
        #expect(IslandCountdown([placed("a", .portal, endsIn: 10)], ready: PortalReady(), at: start.addingTimeInterval(10)) == nil)
    }

    @Test("Content rebuilt from its fields is sorted and capped, and alerts only for a portal outside a Ready")
    func islandFields() throws {
        let ends = [300, 20, 185, 35, 260, 90].map { start.addingTimeInterval($0) }
        let island = try #require(IslandCountdown(portalEnds: ends, portalsBeyond: 1, droneEnd: nil, isAlert: true))
        #expect(island.portalEnds == [20, 35, 90, 185].map { start.addingTimeInterval($0) })
        #expect(island.portalsBeyond == 3)
        #expect(island.isAlert)
        #expect(IslandCountdown(portalEnds: [], droneEnd: nil) == nil)
        let ready = try #require(IslandCountdown(portalEnds: ends, droneEnd: nil, readyUntil: start, isAlert: true))
        #expect(!ready.isAlert)
        let drone = try #require(IslandCountdown(portalEnds: [], droneEnd: start, isAlert: true))
        #expect(!drone.isAlert, "the drone never alerts")
    }

    @Test("The nearest portal countdown's last ten seconds are the alert in the Live Activity; the drone's never")
    func islandAlert() throws {
        for (left, alert) in [(10.5, false), (10.0, true), (3.0, true)] {
            let island = try #require(IslandCountdown([placed("a", .portal, endsIn: left), placed("b", .portal, endsIn: 200)],
                                                      ready: PortalReady(), at: start))
            #expect(island.isAlert == alert, "\(left) s")
        }
        let drone = try #require(IslandCountdown([placed("d", .drone, endsIn: 4)], ready: PortalReady(), at: start))
        #expect(!drone.isAlert)
        let droneFirst = try #require(IslandCountdown([placed("d", .drone, endsIn: 4), placed("p", .portal, endsIn: 60)],
                                                      ready: PortalReady(), at: start))
        #expect(!droneFirst.isAlert && droneFirst.shown?.kind == .portal)
    }

    @Test("Ready shows for three seconds from a portal's end; ends within it share it and lose their band")
    func islandReady() throws {
        let a = placed("a", .portal, endsIn: 20), b = placed("b", .portal, endsIn: 22.5)
        let c = placed("c", .portal, endsIn: 185), drone = placed("d", .drone, endsIn: 21)
        var ready = PortalReady()
        // A ran out; the list heard of it a moment later.
        ready.update(from: [a, b, drone, c], to: [b, drone, c], at: start.addingTimeInterval(20.05))
        #expect(ready.until == start.addingTimeInterval(23))
        let atA = try #require(IslandCountdown([b, drone, c], ready: ready, at: start.addingTimeInterval(20.05)))
        #expect(atA.readyUntil == start.addingTimeInterval(23))
        #expect(atA.portalEnds == [c.end], "B ends within the Ready: it is ready too")
        #expect(!atA.isAlert)
        // The drone running out and B running out within the Ready change
        // nothing but the drone.
        ready.update(from: [b, drone, c], to: [b, c], at: start.addingTimeInterval(21.05))
        ready.update(from: [b, c], to: [c], at: start.addingTimeInterval(22.55))
        #expect(ready.until == start.addingTimeInterval(23))
        let atB = try #require(IslandCountdown([c], ready: ready, at: start.addingTimeInterval(22.55)))
        #expect(atB.portalEnds == atA.portalEnds && atB.readyUntil == atA.readyUntil && atB.droneEnd == nil)
        // Then the next countdown.
        let after = try #require(IslandCountdown([c], ready: ready, at: start.addingTimeInterval(23)))
        #expect(after.readyUntil == nil && after.portalEnds == [c.end])
        // An end past the Ready starts a new one.
        let e = placed("e", .portal, endsIn: 26)
        ready.update(from: [e, c], to: [c], at: start.addingTimeInterval(26.02))
        #expect(ready.until == start.addingTimeInterval(29))
        // Up to half a second early still counts as the end; a countdown
        // taken away earlier than that is not ready.
        var early = PortalReady()
        early.update(from: [placed("x", .portal, endsIn: 10.4)], to: [], at: start.addingTimeInterval(10))
        #expect(early.until == start.addingTimeInterval(13.4))
        var away = PortalReady()
        away.update(from: [c], to: [], at: start.addingTimeInterval(100))
        #expect(away.until == nil && !away.isShown(at: start.addingTimeInterval(100)))
        // Ready alone, with nothing left running.
        var last = PortalReady()
        last.update(from: [c], to: [], at: c.end)
        let alone = try #require(IslandCountdown([], ready: last, at: c.end.addingTimeInterval(1)))
        #expect(alone.shown == nil && alone.readyUntil == c.end.addingTimeInterval(3))
        #expect(IslandCountdown([], ready: last, at: c.end.addingTimeInterval(3)) == nil)
    }

    /// Steps through `list` from `start` by `nextChange`, as the app does,
    /// and returns the moments whose content differed from the one before.
    private func changes(_ list: [PlacedCountdown], until end: Double) -> [(Double, IslandCountdown?)] {
        var running = list, ready = PortalReady()
        var date = start
        var shown = IslandCountdown(running, ready: ready, at: date)
        var seen: [(Double, IslandCountdown?)] = []
        while let next = IslandCountdown.nextChange(in: running, ready: ready, after: date),
              next <= start.addingTimeInterval(end) {
            date = next
            let left = running.filter { $0.end > date }
            ready.update(from: running, to: left, at: date)
            running = left
            let now = IslandCountdown(running, ready: ready, at: date)
            if now != shown { seen.append((date.timeIntervalSince(start), now)) }
            shown = now
        }
        return seen
    }

    @Test("What the Live Activity shows changes only at the nearest's last ten seconds, each Ready and the drone's end")
    func islandMoments() {
        let list = [placed("a", .portal, endsIn: 20), placed("b", .portal, endsIn: 35),
                    placed("c", .portal, endsIn: 185), placed("d", .drone, endsIn: 3130)]
        let seen = changes(list, until: 4000)
        #expect(seen.map(\.0) == [10, 20, 23, 25, 35, 38, 175, 185, 188, 3130], "\(seen.map(\.0))")
        #expect(seen.map { $0.1?.isAlert ?? false } == [true, false, false, true, false, false, true, false, false, false])
        #expect(seen.map { $0.1?.readyUntil != nil } == [false, true, false, false, true, false, false, true, false, false])
        #expect(seen.last.map { $0.1 == nil } == true, "nothing left once the drone's countdown ends")

        // Two portals 2.5 s apart: one Ready, and the second end changes nothing.
        let close = changes([placed("a", .portal, endsIn: 20), placed("b", .portal, endsIn: 22.5)], until: 100)
        #expect(close.map(\.0) == [10, 20, 23], "\(close.map(\.0))")
        #expect(close.last.map { $0.1 == nil } == true)
    }

    // MARK: - When a hack is over

    private func over(_ watch: inout HackEndWatch, _ state: TrackingState, hack: Int, session: UInt64 = 1,
                      resultPanel: Bool = false) -> Bool {
        watch.isOver(state: state, session: CaptureSessionID(rawValue: session), hackID: hack,
                     resultPanelSeen: resultPanel)
    }

    @Test("A hack is over from its completion screen until the next hack, though the tracker then says interrupted")
    func hackEnd() {
        var watch = HackEndWatch()
        let steps: [(TrackingState, Int, Bool, String)] = [
            (.inactive, 0, true, "no hack yet"),
            (.command, 0, false, "command channel"),
            (.presenting, 1, false, "presentation"),
            (.input, 1, false, "input"),
            (.interrupted, 1, false, "game lost during input"),
            (.input, 1, false, "input again"),
            (.completed, 1, true, "completion screen"),
            (.interrupted, 1, true, "after the completion screen"),
            (.presenting, 2, false, "next hack"),
            (.interrupted, 2, false, "next hack lost mid-presentation")
        ]
        for (state, hack, expected, label) in steps {
            #expect(over(&watch, state, hack: hack) == expected, "\(label)")
        }
        // A new capture session numbers its hacks afresh.
        #expect(!over(&watch, .interrupted, hack: 1, session: 2))
    }

    /// A field session: the window covered the header, so
    /// the completion screen was never read and the tracker went from input
    /// to interrupted; the result panel was read.
    @Test("A hack is over once its result panel is read, though its completion screen never was")
    func hackEndByResultPanel() {
        var watch = HackEndWatch()
        let steps: [(TrackingState, Int, Bool, Bool, String)] = [
            (.presenting, 1, false, false, "presentation"),
            (.input, 1, false, false, "input"),
            (.input, 1, true, true, "result panel read, input still retained"),
            (.interrupted, 1, true, true, "result panel, tracker interrupted"),
            (.interrupted, 1, false, true, "result panel gone: gear panels, gear read, map"),
            (.presenting, 2, false, false, "next hack"),
            (.input, 2, false, false, "next hack's input"),
            (.interrupted, 2, false, false, "next hack lost during input")
        ]
        for (state, hack, panel, expected, label) in steps {
            #expect(over(&watch, state, hack: hack, resultPanel: panel) == expected, "\(label)")
        }
        #expect(!over(&watch, .interrupted, hack: 1, session: 2), "a new capture session numbers its hacks afresh")
    }

    @Test("Without a decision a snapshot is over by its phase alone; over, a lost phase reads as waiting")
    func snapshotHackOver() {
        func snapshot(_ state: TrackingState, hackOver: Bool? = nil) -> GlyphDisplaySnapshot {
            GlyphDisplaySnapshot(
                captureSessionID: CaptureSessionID(rawValue: 1), hackID: 1, revision: 1,
                liveness: .live, state: state, phaseSource: .none,
                acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 10,
                expectedSlotCount: 4, slots: [], currentSlotIndex: nil, inputSlotIndex: nil,
                slotCountConflict: false, isFrozen: true, provisionalGlyph: nil,
                provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "", hackOver: hackOver)
        }
        #expect(snapshot(.inactive).hackOver && snapshot(.completed).hackOver)
        #expect(!snapshot(.interrupted).hackOver && !snapshot(.input).hackOver)
        #expect(snapshot(.interrupted).displayStatus(atUptime: 10) == .unknownPhase)
        #expect(snapshot(.interrupted, hackOver: true).displayStatus(atUptime: 10) == .waiting)
        #expect(snapshot(.interrupted, hackOver: true).statusLine(atUptime: 10)
                == snapshot(.inactive).statusLine(atUptime: 10))
    }
}
