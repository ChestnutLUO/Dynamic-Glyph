import Foundation
import Testing
import GlyphRecognition

/// The Live Activity's update budget, on a made-up clock: for each portal
/// countdown its first reading, ten seconds before its end (orange), the
/// reminder's alert (the orange update itself at a lead of ten), its end
/// (Ready) and three seconds later, and nothing in between.
@Suite("Next hack countdown update budget")
struct CountdownDisplayPlanTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Runs a plan on a clock in seconds from `start`, waking it exactly at
    /// each moment it names, and records what it told the displays.
    private struct Clock {
        struct Update {
            let at: Double
            let countdown: IslandCountdown?
            let alert: Int?
        }

        var plan: CountdownDisplayPlan
        private(set) var updates: [Update] = []
        private(set) var windows: [(at: Double, count: Int)] = []
        /// Long cooldowns found, with the second each was found at.
        private(set) var found: [(at: Double, kind: CountdownKind, end: Date)] = []
        private var wake: Date?

        init(lead: Int = 5, enabled: Bool = true, alerts: Bool = true, showsLong: Bool = false) {
            plan = CountdownDisplayPlan(isEnabled: enabled, lead: lead, alerts: alerts, showsLongCooldowns: showsLong)
        }

        static func date(_ seconds: Double) -> Date { CountdownDisplayPlanTests.start.addingTimeInterval(seconds) }

        var updateTimes: [Double] { updates.map(\.at) }
        /// The plan's next moment, in seconds from the start.
        var wakeSeconds: Double? { wake.map { $0.timeIntervalSince(CountdownDisplayPlanTests.start) } }
        var alertTimes: [Double] { updates.filter { $0.alert != nil }.map(\.at) }

        /// Countdowns read at `seconds`, each ending `ends` seconds after the
        /// start: the frame's own clock is 100 at the start, and arrived at
        /// uptime 5000.
        mutating func read(_ ends: [(CountdownKind, Double)], at seconds: Double) {
            let countdowns = ends.map { HackCountdown(kind: $0.0, endTime: 100 + $0.1, sourceTime: 90) }
            let state = HackCountdownState(countdowns: countdowns, revision: 1, asOf: 100 + seconds,
                                           asOfUptime: 5000 + seconds)
            record(plan.receive(state, nowUptime: 5000 + seconds, now: Self.date(seconds)), at: seconds)
        }

        mutating func setEnabled(_ enabled: Bool, at seconds: Double) {
            record(plan.setEnabled(enabled, at: Self.date(seconds)), at: seconds)
        }

        mutating func setLead(_ lead: Int, at seconds: Double) {
            record(plan.setLead(lead, at: Self.date(seconds)), at: seconds)
        }

        mutating func reset(at seconds: Double) {
            record(plan.reset(), at: seconds)
        }

        /// A hack starts or is over at `seconds`, the Island busy for as
        /// long as it runs.
        mutating func hack(_ running: Bool, at seconds: Double) {
            record(plan.setFrame(hackRunning: running, busy: running, at: Self.date(seconds)), at: seconds)
        }

        /// No hack runs; the Island is busy with its result or gear, or free.
        mutating func busy(_ busy: Bool, at seconds: Double) {
            record(plan.setFrame(hackRunning: false, busy: busy, at: Self.date(seconds)), at: seconds)
        }

        mutating func setAlerts(_ alerts: Bool, at seconds: Double) {
            record(plan.setAlerts(alerts, at: Self.date(seconds)), at: seconds)
        }

        /// Wakes the plan at a moment it did not name, as a late task would.
        mutating func advance(to seconds: Double) {
            record(plan.advance(to: Self.date(seconds)), at: seconds)
        }

        /// Follows the plan's own moments up to `seconds`.
        mutating func run(until seconds: Double) {
            while let next = wake, next <= Self.date(seconds) {
                record(plan.advance(to: next), at: next.timeIntervalSince(CountdownDisplayPlanTests.start))
            }
        }

        mutating func setShowsLong(_ shows: Bool, at seconds: Double) {
            record(plan.setShowsLongCooldowns(shows, at: Self.date(seconds)), at: seconds)
        }

        private mutating func record(_ output: CountdownDisplayPlan.Output, at seconds: Double) {
            if let window = output.window { windows.append((seconds, window.count)) }
            found += output.found.map { (seconds, $0.kind, $0.end) }
            if let update = output.activity {
                updates.append(Update(at: seconds, countdown: update.countdown, alert: update.reminder?.secondsBefore))
            }
            wake = output.nextWake
        }

        func update(at seconds: Double) -> Update? { updates.first { abs($0.at - seconds) < 1e-6 } }
    }

    private func close(_ times: [Double], _ expected: [Double]) -> Bool {
        times.count == expected.count && zip(times, expected).allSatisfy { abs($0 - $1) < 1e-6 }
    }

    @Test("One portal: first reading, orange, the alert, Ready and its end, nothing else")
    func onePortal() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        // The capture delivers the same countdown again and again.
        for second in 1...100 { clock.read([(.portal, 120)], at: Double(second)) }
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 115, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [115]))
        #expect(clock.update(at: 115)?.alert == 5)
        let first = try #require(clock.update(at: 0)?.countdown)
        #expect(first.portalEnds == [Clock.date(120)] && !first.isAlert && first.readyUntil == nil)
        #expect(clock.update(at: 110)?.countdown?.isAlert == true)
        #expect(clock.update(at: 115)?.countdown == clock.update(at: 110)?.countdown, "the alert changes nothing shown")
        let ready = try #require(clock.update(at: 120)?.countdown)
        #expect(ready.readyUntil == Clock.date(123) && ready.portalEnds.isEmpty)
        #expect(clock.update(at: 123).map { $0.countdown == nil } == true)
        #expect(clock.windows.map { $0.at } == [0, 120] && clock.windows.map { $0.count } == [1, 0])
    }

    @Test("At a lead of ten seconds the alert is the orange update")
    func leadTenMerges() {
        var clock = Clock(lead: 10)
        clock.read([(.portal, 120)], at: 0)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [110]))
        #expect(clock.update(at: 110)?.countdown?.isAlert == true)
    }

    @Test("Several portals: four updates each after the first reading, the bands nearest first")
    func severalPortals() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 340), (.portal, 60), (.portal, 200)], at: 0)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 50, 55, 60, 63, 190, 195, 200, 203, 330, 335, 340, 343]),
                "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [55, 195, 335]))
        let first = try #require(clock.update(at: 0)?.countdown)
        #expect(first.portalEnds == [60, 200, 340].map(Clock.date))
        #expect(clock.update(at: 63)?.countdown?.portalEnds == [200, 340].map(Clock.date))
        #expect(clock.update(at: 63)?.countdown?.readyUntil == nil)
    }

    @Test("More than four portals: four bands and the rest counted beyond")
    func beyondFour() throws {
        var clock = Clock(lead: 5)
        clock.read((1...6).map { (.portal, Double($0) * 100) }, at: 0)
        let first = try #require(clock.update(at: 0)?.countdown)
        #expect(first.portalEnds.count == 4 && first.portalsBeyond == 2)
        #expect(first.shown?.othersRunning == 5)
    }

    @Test("Portals that end within three seconds share one Ready and one alert")
    func sharedReady() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 60), (.portal, 62)], at: 0)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 50, 55, 60, 63]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [55]))
        let ready = try #require(clock.update(at: 60)?.countdown)
        #expect(ready.portalEnds.isEmpty, "the second is ready too, and has no band")
        #expect(ready.readyUntil == Clock.date(63))
        #expect(clock.windows.map { $0.count } == [2, 1, 0], "the window hears of each end")

        var apart = Clock(lead: 5)
        apart.read([(.portal, 60), (.portal, 63.5)], at: 0)
        apart.run(until: 1000)
        #expect(close(apart.updateTimes, [0, 50, 55, 58.5, 60, 63, 63.5, 66.5]), "\(apart.updateTimes)")
        #expect(close(apart.alertTimes, [55, 58.5]))
        #expect(apart.update(at: 60)?.countdown?.isAlert == false, "no orange during Ready")
        #expect(apart.update(at: 63)?.countdown?.isAlert == true)
    }

    @Test("Shown on its hour, the drone costs an update when read and one when it ends; it never alerts, turns orange or says Ready")
    func drone() throws {
        var clock = Clock(lead: 10, showsLong: true)
        clock.read([(.drone, 1800)], at: 0)
        clock.run(until: 4000)
        #expect(close(clock.updateTimes, [0, 1800]), "\(clock.updateTimes)")
        #expect(clock.alertTimes.isEmpty)
        let first = try #require(clock.update(at: 0)?.countdown)
        #expect(first.droneEnd == Clock.date(1800) && first.portalEnds.isEmpty && !first.isAlert)
        #expect(first.shown?.kind == .drone)
        #expect(clock.update(at: 1800).map { $0.countdown == nil } == true)

        var both = Clock(lead: 5)
        both.read([(.drone, 30), (.portal, 60)], at: 0)
        both.run(until: 4000)
        #expect(close(both.updateTimes, [0, 30, 50, 55, 60, 63]), "\(both.updateTimes)")
        #expect(both.update(at: 0)?.countdown?.shown?.kind == .portal, "a portal before the drone, even one ending later")
        #expect(both.update(at: 30)?.countdown?.droneEnd == nil)
        #expect(close(both.alertTimes, [55]))
    }

    @Test("With long cooldowns hidden, a drone with more than five minutes left shows only from five minutes, on five minutes")
    func longDroneHidden() throws {
        var clock = Clock(lead: 10)
        clock.read([(.drone, 1800)], at: 0)
        #expect(clock.wakeSeconds == 1500, "woken when five minutes are left")
        clock.run(until: 4000)
        #expect(close(clock.updateTimes, [1500, 1800]), "nothing until five minutes are left: \(clock.updateTimes)")
        #expect(clock.windows.map(\.at) == [1500, 1800] && clock.windows.map(\.count) == [1, 0])
        let shown = try #require(clock.update(at: 1500)?.countdown)
        #expect(shown.droneEnd == Clock.date(1800) && !shown.droneOnHourScale)
        #expect(clock.alertTimes.isEmpty)

        // Under the Next hack reminder: off, the drone under five minutes is not shown either.
        var off = Clock(lead: 10, enabled: false)
        off.read([(.drone, 1800)], at: 0)
        #expect(off.wakeSeconds == nil, "never woken for a drone it cannot show")
        off.run(until: 4000)
        #expect(off.updateTimes.isEmpty || off.updates.allSatisfy { $0.countdown == nil }, "\(off.updateTimes)")
        #expect(off.windows.allSatisfy { $0.count == 0 })

        // Show long cooldowns on mid-way: the drone comes back at once, on its hour.
        var shows = Clock(lead: 10)
        shows.read([(.drone, 1800)], at: 0)
        shows.setShowsLong(true, at: 60)
        #expect(shows.update(at: 60)?.countdown?.droneOnHourScale == true)
        #expect(shows.windows.last.map { $0.at == 60 && $0.count == 1 } == true)
        shows.setShowsLong(false, at: 120)
        #expect(shows.update(at: 120).map { $0.countdown == nil } == true)
    }

    @Test("A long cooldown is found once, when first read with more than five minutes left, whatever the settings")
    func longFound() {
        var clock = Clock(lead: 5, enabled: false)
        clock.read([(.drone, 1800)], at: 0)
        for second in 1...30 { clock.read([(.drone, 1800)], at: Double(second)) }
        clock.run(until: 4000)
        #expect(clock.found.count == 1 && clock.found.first?.end == Clock.date(1800))

        var short = Clock(lead: 5)
        short.read([(.drone, 299)], at: 0)
        #expect(short.found.isEmpty, "under five minutes: shown at once, never found")
        #expect(short.update(at: 0)?.countdown?.droneEnd == Clock.date(299))

        var portal = Clock(lead: 5)
        portal.read([(.portal, 900)], at: 0)
        #expect(portal.found.isEmpty, "portal cooldowns are never long")

        var restarted = Clock(lead: 5)
        restarted.read([(.drone, 1800)], at: 0)
        restarted.reset(at: 10)
        restarted.read([(.drone, 1800)], at: 20)
        #expect(restarted.found.count == 2, "the plan forgets at reset; the reminder's groups tell the two apart")
    }

    @Test("A burnout first read with more than five minutes left is found once and never shown, whatever the settings")
    func longBurnout() {
        for (enabled, showsLong) in [(true, false), (true, true), (false, true)] {
            var clock = Clock(lead: 5, enabled: enabled, showsLong: showsLong)
            clock.read([(.burnout, 12_545)], at: 0)
            for second in 1...30 { clock.read([(.burnout, 12_545)], at: Double(second)) }
            #expect(clock.found.count == 1 && clock.found.first?.kind == .burnout, "\(enabled) \(showsLong)")
            #expect(clock.found.first?.end == Clock.date(12_545))
            #expect(clock.wakeSeconds == nil, "never woken for a burnout it never shows")
            // Read again with under five minutes left, it stays hidden.
            clock.read([(.burnout, 12_545)], at: 12_400)
            clock.run(until: 13_000)
            #expect(clock.updates.allSatisfy { $0.countdown == nil }, "\(clock.updateTimes)")
            #expect(clock.windows.allSatisfy { $0.count == 0 })
            #expect(clock.alertTimes.isEmpty)
            #expect(clock.found.count == 1)
        }
        // Beside a portal's cooldown, the burnout changes nothing it shows.
        var both = Clock(lead: 5)
        both.read([(.burnout, 9_000), (.portal, 60)], at: 0)
        both.run(until: 10_000)
        #expect(close(both.updateTimes, [0, 50, 55, 60, 63]), "\(both.updateTimes)")
        #expect(both.update(at: 0)?.countdown?.portalEnds == [Clock.date(60)])
        #expect(both.windows.map(\.count) == [1, 0])
    }

    @Test("A burnout first read with five minutes or less left is a short cooldown: shown, alerted and ready, never found")
    func shortBurnout() throws {
        var clock = Clock(lead: 5)
        clock.read([(.burnout, 120)], at: 0)
        for second in 1...100 { clock.read([(.burnout, 120)], at: Double(second)) }
        clock.run(until: 1000)
        #expect(clock.found.isEmpty)
        #expect(close(clock.updateTimes, [0, 110, 115, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [115]))
        let first = try #require(clock.update(at: 0)?.countdown)
        #expect(first.portalEnds == [Clock.date(120)] && first.shown?.kind == .portal)
        #expect(clock.update(at: 120)?.countdown?.readyUntil == Clock.date(123))

        var off = Clock(lead: 5, enabled: false)
        off.read([(.burnout, 120)], at: 0)
        off.run(until: 1000)
        #expect(off.found.isEmpty && off.alertTimes.isEmpty, "under the Next hack reminder, as a portal's")
        #expect(off.updates.allSatisfy { $0.countdown == nil })
    }

    @Test("A short cooldown keeps the Island busy through its Ready and for ten seconds after its alert")
    func shortBusy() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        #expect(clock.plan.shortBusyUntil(at: Clock.date(0)) == nil)
        clock.run(until: 116)
        #expect(clock.plan.shortBusyUntil(at: Clock.date(116)) == Clock.date(125), "ten seconds after the alert at 115")
        clock.run(until: 121)
        #expect(clock.plan.shortBusyUntil(at: Clock.date(121)) == Clock.date(125), "the later of Ready's end and the alert's")
        clock.run(until: 125)
        #expect(clock.plan.shortBusyUntil(at: Clock.date(125)) == nil)
        #expect(close(clock.updateTimes, [0, 110, 115, 120, 123]), "the busy window's end sends nothing: \(clock.updateTimes)")
    }

    @Test("The setting off mid-countdown withdraws everything; on again before the end, the alert comes back")
    func settingOff() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.setEnabled(false, at: 30)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 30]), "\(clock.updateTimes)")
        #expect(clock.update(at: 30).map { $0.countdown == nil } == true)
        #expect(clock.windows.last?.count == 0)
        #expect(clock.alertTimes.isEmpty)

        var back = Clock(lead: 5)
        back.read([(.portal, 120)], at: 0)
        back.setEnabled(false, at: 30)
        back.setEnabled(true, at: 100)
        back.run(until: 1000)
        #expect(close(back.updateTimes, [0, 30, 100, 110, 115, 120, 123]), "\(back.updateTimes)")
        #expect(close(back.alertTimes, [115]))

        var late = Clock(lead: 5)
        late.read([(.portal, 120)], at: 0)
        late.setEnabled(false, at: 30)
        late.setEnabled(true, at: 130)
        late.run(until: 1000)
        #expect(close(late.updateTimes, [0, 30]), "nothing left to show: \(late.updateTimes)")
    }

    @Test("A new lead moves the alert")
    func leadChange() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.setLead(15, at: 50)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 105, 110, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [105]))
    }

    @Test("Capture stopping tells both displays there is nothing, and nothing follows")
    func captureStops() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120), (.drone, 600)], at: 0)
        clock.run(until: 112)
        clock.reset(at: 112)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 112]), "\(clock.updateTimes)")
        #expect(clock.update(at: 112).map { $0.countdown == nil && $0.alert == nil } == true)
        #expect(clock.windows.last?.count == 0)
        #expect(clock.alertTimes.isEmpty)
    }

    // MARK: - During a hack

    @Test("During a hack the countdowns push nothing, not even their alert; the window still hears of each end")
    func nothingDuringHack() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.hack(true, at: 100)
        clock.run(until: 130)
        #expect(close(clock.updateTimes, [0]), "orange, the alert, Ready and its end all fell in the hack: \(clock.updateTimes)")
        #expect(clock.windows.map { $0.at } == [0, 120], "the floating window is not a Live Activity")
        clock.hack(false, at: 130)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 130]), "\(clock.updateTimes)")
        #expect(clock.alertTimes.isEmpty, "its cooldown ended in the hack: no alert after it")
        let after = try #require(clock.update(at: 130))
        #expect(after.countdown == nil, "the current state: nothing runs any more")
        #expect(after.alert == nil)
    }

    @Test("A reminder due while the result or gear keeps the Island busy waits until it is free")
    func heldWhileBusy() throws {
        // A field session: the hack over 0.3 s before the reminder
        // was due, its result panel on screen.
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.hack(true, at: 100)
        clock.busy(true, at: 114.7)
        clock.run(until: 117)
        #expect(clock.alertTimes.isEmpty, "\(clock.alertTimes)")
        #expect(clock.update(at: 114.7)?.countdown?.isAlert == true, "the content is sent again, orange")
        clock.busy(false, at: 117)
        clock.run(until: 1000)
        #expect(close(clock.alertTimes, [117]), "\(clock.alertTimes)")
        #expect(clock.update(at: 117)?.alert == 3)
    }

    @Test("A reminder held while busy gives no alert once its cooldown has ended")
    func heldWhileBusyEnded() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.run(until: 112)
        clock.busy(true, at: 112)
        clock.run(until: 125)
        clock.busy(false, at: 125)
        clock.run(until: 1000)
        #expect(clock.alertTimes.isEmpty, "\(clock.alertTimes)")
        #expect(close(clock.updateTimes, [0, 110, 120, 123]), "the countdown's own updates all went out: \(clock.updateTimes)")
    }

    @Test("Of two held reminders, one ended and one running, the alert is for the one still running")
    func heldOneEndedOneRunning() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 60), (.portal, 90)], at: 0)
        clock.hack(true, at: 40)
        clock.run(until: 87)
        clock.hack(false, at: 87)
        clock.run(until: 1000)
        #expect(close(clock.alertTimes, [87]), "\(clock.alertTimes)")
        #expect(clock.update(at: 87)?.alert == 3)
    }

    @Test("With the alert off the countdown's updates go out and nothing alerts; turned on, the next reminder does")
    func alertsOff() {
        var clock = Clock(lead: 5, alerts: false)
        clock.read([(.portal, 120)], at: 0)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 120, 123]), "\(clock.updateTimes)")
        #expect(clock.alertTimes.isEmpty)
        clock.read([(.portal, 1120)], at: 1000)
        clock.setAlerts(true, at: 1001)
        clock.run(until: 2000)
        #expect(close(clock.alertTimes, [1115]), "\(clock.alertTimes)")
    }

    @Test("Turning the alert off drops a reminder a hack holds")
    func alertsOffDropsHeld() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.hack(true, at: 112)
        clock.run(until: 116)
        clock.setAlerts(false, at: 116)
        clock.hack(false, at: 117)
        clock.run(until: 1000)
        #expect(clock.alertTimes.isEmpty, "\(clock.alertTimes)")
    }

    @Test("A reminder held by a hack goes out as soon as the hack is over, with the seconds then left")
    func heldReminderStillRunning() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.run(until: 112)
        clock.hack(true, at: 112)
        clock.run(until: 117)
        clock.hack(false, at: 117)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 117, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [117]))
        #expect(clock.update(at: 117)?.alert == 3)
        #expect(clock.update(at: 117)?.countdown?.isAlert == true)
    }

    @Test("Two portals whose cooldowns both ended during one hack give one update after it and no alert")
    func twoHeldOneAlert() throws {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 60), (.portal, 90)], at: 0)
        clock.hack(true, at: 40)
        clock.run(until: 100)
        clock.hack(false, at: 100)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 100]), "\(clock.updateTimes)")
        #expect(clock.alertTimes.isEmpty, "\(clock.alertTimes)")
    }

    @Test("Outside a hack the alert comes on time, as before; a hack that ended before changes nothing")
    func alertOutsideHack() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 120)], at: 0)
        clock.hack(true, at: 10)
        clock.hack(false, at: 20)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 110, 115, 120, 123]), "\(clock.updateTimes)")
        #expect(close(clock.alertTimes, [115]))
        #expect(clock.update(at: 115)?.alert == 5)
    }

    @Test("A countdown read during a hack is shown once the hack is over")
    func readDuringHack() {
        var clock = Clock(lead: 5)
        clock.hack(true, at: 0)
        clock.read([(.portal, 120)], at: 5)
        clock.hack(false, at: 30)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [30, 110, 115, 120, 123]), "\(clock.updateTimes)")
        #expect(clock.update(at: 30)?.alert == nil)
        #expect(clock.update(at: 30)?.countdown?.portalEnds == [Clock.date(120)])
    }

    @Test("A countdown withdrawn during the hack before its end leaves no alert behind")
    func withdrawnDuringHack() {
        var clock = Clock(lead: 5)
        clock.read([(.portal, 60)], at: 0)
        clock.hack(true, at: 50)
        clock.run(until: 57)
        clock.read([], at: 57)
        clock.hack(false, at: 70)
        clock.run(until: 1000)
        #expect(close(clock.updateTimes, [0, 70]), "\(clock.updateTimes)")
        #expect(clock.alertTimes.isEmpty)
        #expect(clock.update(at: 70).map { $0.countdown == nil } == true)
    }

    @Test("Woken late, as after a suspension: the alert still comes before the end, never after it")
    func lateWake() throws {
        var beforeEnd = Clock(lead: 5)
        beforeEnd.read([(.portal, 120)], at: 0)
        beforeEnd.advance(to: 117)
        #expect(close(beforeEnd.alertTimes, [117]))
        #expect(beforeEnd.update(at: 117)?.countdown?.isAlert == true)

        var afterEnd = Clock(lead: 5)
        afterEnd.read([(.portal, 120)], at: 0)
        afterEnd.advance(to: 121)
        #expect(afterEnd.alertTimes.isEmpty)
        let ready = try #require(afterEnd.update(at: 121)?.countdown)
        #expect(ready.readyUntil == Clock.date(123), "the Ready runs from the end, not from the wake")
        afterEnd.run(until: 1000)
        #expect(close(afterEnd.updateTimes, [0, 121, 123]))
    }
}
