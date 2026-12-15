import CoreGraphics
import CoreVideo
import Foundation
import Testing
import GlyphRecognition
import GlyphRecognitionImages

@Suite("Next hack countdown in the Live Activity")
struct CountdownActivityTests {
    private let end = Date(timeIntervalSinceReferenceDate: 800_000_118)

    private func content(phase: TrackingState = .inactive) -> GlyphActivityContentState {
        GlyphActivityContentState(slots: [], phase: phase.rawValue, statusLine: "Waiting for a Glyph hack",
                                  predictionState: "unavailable", candidateCount: 0, expectedSlotCount: nil,
                                  hackID: 1, revision: 1, isProvisional: false)
    }

    private func portals(_ offsets: [Double], beyond: Int = 0, drone: Double? = nil, ready: Double? = nil,
                         alert: Bool = false) -> IslandCountdown? {
        IslandCountdown(portalEnds: offsets.map { end.addingTimeInterval($0) }, portalsBeyond: beyond,
                        droneEnd: drone.map { end.addingTimeInterval($0) },
                        readyUntil: ready.map { end.addingTimeInterval($0) }, isAlert: alert)
    }

    /// The content as the 1.3.1 build encodes it: every field it had, no
    /// countdown.
    private let olderPayload = """
        {"slots":[],"phase":"inactive","statusLine":"Waiting for a Glyph hack","predictionState":"unavailable",
         "candidateCount":0,"upcoming":[],"indicatorsObstructed":false,"statusTone":"idle","hackID":1,
         "revision":1,"isProvisional":false,"animatesUpdates":false}
        """

    @Test("Content from an older build decodes with no countdown, and the countdowns survive the payload")
    func olderContentDecodes() throws {
        let older = try JSONDecoder().decode(GlyphActivityContentState.self, from: Data(olderPayload.utf8))
        #expect(older.countdown == nil)
        #expect(!older.compactShowsCountdown)
        var withCountdown = older
        withCountdown.countdown = portals([0, 40, 90, 200], beyond: 2, drone: 3000, ready: -5, alert: false)
        let data = try JSONEncoder().encode(withCountdown)
        let decoded = try JSONDecoder().decode(GlyphActivityContentState.self, from: data)
        #expect(decoded == withCountdown)
        let countdown = try #require(decoded.countdown)
        #expect(countdown.portalEnds.count == 4 && countdown.portalsBeyond == 2)
        #expect(countdown.shown == CountdownShown(kind: .portal, end: end, othersRunning: 5))
        // Without one, nothing new is written: the payload an older widget
        // reads is what it was.
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as? [String: Any]
        let countdownKeys: Set = ["portalEnds", "portalsBeyond", "droneEnd", "readyUntil", "countdownAlert"]
        #expect(plain?.keys.contains { countdownKeys.contains($0) } == false)
    }

    @Test("A long cooldown's question survives the payload, changes the key, and an older payload has none")
    func longCooldownContent() throws {
        let older = try JSONDecoder().decode(GlyphActivityContentState.self, from: Data(olderPayload.utf8))
        #expect(older.longCooldown == nil && older.compactLongCooldown == nil)
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as? [String: Any]
        #expect(plain?.keys.contains("longCooldown") == false && plain?.keys.contains("droneOnFiveMinutes") == false)
        var asking = older
        asking.hackOver = true
        asking.longCooldown = LongCooldownDisplay(phase: .asking, clusterID: "drone-800003000000", kind: .drone,
                                                  count: 1, firstEnd: end, lastEnd: end)
        let decoded = try JSONDecoder().decode(GlyphActivityContentState.self, from: JSONEncoder().encode(asking))
        #expect(decoded == asking)
        #expect(asking.semanticKey != older.semanticKey)
        var set = asking
        set.longCooldown?.phase = .set
        #expect(set.semanticKey != asking.semanticKey && set.compactKey != asking.compactKey)
        guard case .longCooldown(let shown, nil) = asking.mainContent else {
            Issue.record("after a hack the question takes the main content")
            return
        }
        #expect(shown.phase == .asking)
        #expect(asking.compactLongCooldown != nil)
        var reading = asking
        reading.gear = GearDropDisplay(state: .reading, hackID: 1)
        #expect(reading.mainContent == .hack && reading.compactLongCooldown == nil, "gear being read keeps the Island")
        var watching = asking
        watching.gear = GearDropDisplay(state: .watching, hackID: nil)
        #expect(watching.compactLongCooldown != nil, "gear-only capture between drops gives way")
    }

    @Test("A drone drawn on five minutes says so in the payload; on its hour, nothing new is written")
    func droneScale() throws {
        var state = content(phase: .completed)
        state.countdown = IslandCountdown(portalEnds: [], droneEnd: end, droneOnHourScale: false)
        #expect(state.droneOnFiveMinutes == true)
        let decoded = try JSONDecoder().decode(GlyphActivityContentState.self, from: JSONEncoder().encode(state))
        #expect(decoded.countdown?.droneOnHourScale == false)
        state.countdown = IslandCountdown(portalEnds: [], droneEnd: end)
        #expect(state.droneOnFiveMinutes == nil && state.countdown?.droneOnHourScale == true)
        state.countdown = IslandCountdown(portalEnds: [end], droneEnd: nil, droneOnHourScale: false)
        #expect(state.droneOnFiveMinutes == nil, "no drone, no scale")
    }

    @Test("The fullest countdown adds under 200 bytes, and a full hack with it stays under 2 KB of the 4 KB limit")
    func encodedSize() throws {
        let slot = GlyphActivityContentState.Slot(
            provenance: .observed, name: "advance", shape: "0123456789",
            inputCheck: InputCheckDisplay(verdict: .matched, expectedGlyph: "advance", sourceTime: 1000, attemptID: 1,
                                          showsSymbol: true))
        var full = content(phase: .input)
        full.slots = Array(repeating: slot, count: 5)
        full.upcoming = Array(repeating: slot, count: 2)
        full.statusLine = String(repeating: "x", count: 60)
        full.gear = GearDropDisplay(state: .reading, hackID: 1, itemCount: 12, waitingCount: 2)
        let without = try JSONEncoder().encode(full).count
        // Every field of the countdown at its longest: four ends, a count
        // beyond, the drone, Ready and the alert flag.
        full.countdown = IslandCountdown(portalEnds: (0..<4).map { end.addingTimeInterval(Double($0) * 37.123_456) },
                                         portalsBeyond: 12, droneEnd: end.addingTimeInterval(3599.987_654),
                                         readyUntil: end.addingTimeInterval(2.999_999), isAlert: false)
        full.countdownAlert = true
        let with = try JSONEncoder().encode(full).count
        #expect(with - without < 200, "the countdown takes \(with - without) bytes")
        #expect(with < 2048, "the content takes \(with) bytes")
    }

    /// To the byte, what the Island gets after a hack with six portal
    /// countdowns, the drone and the alert: four band ends, two beyond.
    /// A field added to the content, or a countdown field written when it
    /// is not in use, shows here first.
    @Test("After a hack the fullest countdown content is exactly these 388 bytes")
    func exactEncodedSize() throws {
        var after = content(phase: .completed)
        after.hackOver = true
        after.countdown = IslandCountdown(portalEnds: (0..<6).map { end.addingTimeInterval(Double($0) * 38) },
                                          droneEnd: end.addingTimeInterval(3600), isAlert: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(after), as: UTF8.self)
        let expected = #"{"animatesUpdates":false,"candidateCount":0,"countdownAlert":true,"droneEnd":800003718,"#
            + #""hackID":1,"hackOver":true,"indicatorsObstructed":false,"isProvisional":false,"phase":"completed","#
            + #""portalEnds":[800000118,800000156,800000194,800000232],"portalsBeyond":2,"#
            + #""predictionState":"unavailable","revision":1,"slots":[],"statusLine":"Waiting for a Glyph hack","#
            + #""statusTone":"idle","upcoming":[]}"#
        #expect(json == expected)
        #expect(try JSONEncoder().encode(after).count == 388)
        #expect(expected.utf8.count == 388)
    }

    /// The content as an earlier build encodes it with a countdown.
    private let countdownPayload = """
        {"slots":[{"provenance":"observed","name":"see","shape":"038"}],"phase":"completed",
         "statusLine":"Hack complete","predictionState":"resolved","candidateCount":1,"upcoming":[],
         "indicatorsObstructed":false,"statusTone":"done","hackID":3,"revision":9,"isProvisional":false,
         "animatesUpdates":false,"countdownEnd":816000118,"countdownKind":"portal","countdownsRunning":2}
        """

    @Test("Content from the first countdown build decodes; its countdown keys are ignored, and it falls back on the phase")
    func firstCountdownBuildDecodes() throws {
        let older = try JSONDecoder().decode(GlyphActivityContentState.self, from: Data(countdownPayload.utf8))
        #expect(older.hackOver == nil)
        #expect(older.countdown == nil)
        #expect(older.mainContent == .waiting, "completed: the hack is over, and nothing counts down")
        var over = content(phase: .interrupted)
        over.hackOver = true
        let data = try JSONEncoder().encode(over)
        #expect(try JSONDecoder().decode(GlyphActivityContentState.self, from: data) == over)
        // Not over, nothing new is written.
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(content(phase: .input)))
            as? [String: Any]
        #expect(plain?.keys.contains("hackOver") == false)
    }

    @Test("Once the hack is over the Island and Lock Screen show the countdown, or the waiting text, not its tiles")
    func layoutAfterTheHack() throws {
        let shown = try #require(portals([0, 60]))
        let tiles: [GlyphActivityContentState.Slot] = [.init(provenance: .observed, name: "see", shape: "038")]
        func state(_ phase: TrackingState, over: Bool?, countdown: IslandCountdown?,
                   gear: GearDropDisplay? = nil) -> GlyphActivityContentState {
            var state = content(phase: phase)
            state.slots = tiles
            state.hackOver = over
            state.countdown = countdown
            state.gear = gear
            return state
        }
        // The hack is over: on its completion screen, after it, and before any hack.
        for (phase, over) in [(TrackingState.completed, true), (.interrupted, true), (.inactive, true),
                              (.completed, nil), (.inactive, nil)] {
            #expect(state(phase, over: over, countdown: shown).mainContent == .countdown(shown), "\(phase) \(String(describing: over))")
            #expect(state(phase, over: over, countdown: nil).mainContent == .waiting, "\(phase) \(String(describing: over))")
        }
        // A hack is running, or the game was lost in the middle of one: its
        // tiles stay, with the countdown beside the camera.
        for phase in [TrackingState.command, .presenting, .input, .interrupted] {
            #expect(state(phase, over: nil, countdown: shown).mainContent == .hack, "\(phase)")
            #expect(state(phase, over: nil, countdown: nil).mainContent == .hack, "\(phase)")
        }
        // A gear panel being read keeps the gear status, whether the hack is over or not.
        for gearState in [GearDropDisplay.State.waiting, .reading, .read, .partial, .unattached, .notRead] {
            let gear = GearDropDisplay(state: gearState, hackID: 1, itemCount: 3)
            #expect(state(.completed, over: true, countdown: shown, gear: gear).mainContent == .hack, "\(gearState)")
            #expect(state(.interrupted, over: true, countdown: nil, gear: gear).mainContent == .hack, "\(gearState)")
        }
        // Gear-only capture between drops gives way to a countdown, as the compact Island does.
        let watching = GearDropDisplay(state: .watching, hackID: nil, itemCount: 4)
        #expect(state(.inactive, over: true, countdown: shown, gear: watching).mainContent == .countdown(shown))
        #expect(state(.inactive, over: true, countdown: nil, gear: watching).mainContent == .hack)
    }

    @Test("Each part of the countdowns changes the send key, and frames with the same countdowns send nothing")
    func updateSchedule() throws {
        var first = content()
        first.countdown = portals([0])
        var same = content()
        same.countdown = portals([0])
        #expect(first.semanticKey == same.semanticKey)
        #expect(first.semanticKey != content().semanticKey)
        let variants: [IslandCountdown?] = [portals([0]), portals([0, 60]), portals([0], beyond: 1),
                                            portals([0], drone: 600), portals([], drone: 600),
                                            portals([60], ready: 3), portals([], ready: 3), portals([0], alert: true),
                                            portals([1])]
        let keys = variants.map { countdown -> String in
            var state = first
            state.countdown = countdown
            return state.semanticKey
        }
        #expect(Set(keys).count == variants.count)

        // Frames keep arriving with the same countdown: one update, then none.
        var schedule = ActivityUpdateSchedule<GlyphActivityContentState>()
        schedule.didSend(key: content().semanticKey, at: 0)
        var sent = 0
        for tick in 1...200 {
            let now = Double(tick) / 20
            if let delay = schedule.offer(same, key: same.semanticKey, freshUntil: nil, at: now), delay == 0,
               schedule.take(at: now) != nil {
                schedule.sendFinished()
                sent += 1
            }
        }
        #expect(sent == 1)
    }

    @Test("The compact Island shows the countdown only with no hack on screen and no gear being read")
    func compactPrecedence() throws {
        let drone = try #require(portals([], drone: 600))
        for phase in [TrackingState.inactive, .completed] {
            var state = content(phase: phase)
            state.countdown = drone
            #expect(state.compactShowsCountdown, "\(phase)")
            #expect(state.compactKey != content(phase: phase).compactKey)
        }
        for phase in [TrackingState.command, .presenting, .input, .interrupted] {
            var state = content(phase: phase)
            state.countdown = drone
            #expect(!state.compactShowsCountdown, "\(phase)")
        }
        var guided = content(phase: .completed)
        guided.countdown = drone
        guided.upcoming = [.init(provenance: .observed, name: "alpha", shape: "038")]
        #expect(!guided.compactShowsCountdown)
        var reading = content(phase: .completed)
        reading.countdown = drone
        reading.gear = GearDropDisplay(state: .reading, hackID: 1, waitingCount: 1)
        #expect(!reading.compactShowsCountdown)
        var watching = content()
        watching.countdown = drone
        watching.gear = GearDropDisplay(state: .watching, hackID: nil, itemCount: 4)
        #expect(watching.compactShowsCountdown, "gear-only capture between drops")
    }

    @Test("After the completion screen the compact Island keeps the countdown, not the finished hack's badge")
    func compactAfterCompletionScreen() throws {
        // Past the completion screen the phase reads interrupted, as when
        // the game is lost mid-hack; only the hack-over flag tells them apart.
        var after = content(phase: .interrupted)
        after.slots = [.init(provenance: .observed, name: "see", shape: "038")]
        after.countdown = portals([0])
        #expect(!after.compactShowsCountdown, "lost mid-hack: the hack's badge")
        after.hackOver = true
        #expect(after.compactShowsCountdown)
        #expect(after.mainContent == .countdown(try #require(portals([0]))))
    }

    @Test("A Ready shows with or without portals left; the alert needs a portal and no Ready")
    func readyAndAlert() throws {
        let ready = try #require(portals([], ready: 3))
        #expect(ready.shown == nil && ready.readyUntil != nil)
        #expect(portals([], ready: 3, alert: true)?.isAlert == false)
        #expect(portals([5], ready: 3, alert: true)?.isAlert == false)
        #expect(portals([], drone: 60, alert: true)?.isAlert == false, "the drone never alerts")
        #expect(portals([5], alert: true)?.isAlert == true)
        var state = content()
        state.countdown = ready
        #expect(state.compactShowsCountdown)
        state.countdown = nil
        #expect(state.portalEnds == nil && state.readyUntil == nil && state.countdownAlert == nil)
    }
}

@MainActor
@Suite("Next hack countdown presenter")
struct CountdownPresenterTests {
    @Test("Each delivery updates the displays once; the setting off tells both there is nothing")
    func settingGovernsDisplays() {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5)
        var windows: [Int] = []
        var activity: [IslandCountdown?] = []
        presenter.onWindow = { list, _ in windows.append(list.count) }
        presenter.onActivity = { countdown, _, _ in activity.append(countdown) }
        let uptime = ProcessInfo.processInfo.systemUptime
        let state = HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)],
                                       revision: 1, asOf: 100, asOfUptime: uptime)
        presenter.receive(state)
        presenter.receive(state)
        #expect(windows == [1])
        #expect(activity.count == 1)
        #expect(activity.last??.portalEnds.count == 1)

        presenter.isEnabled = false
        #expect(windows.last == 0)
        #expect(activity.last == .some(nil))

        presenter.isEnabled = true
        #expect(windows.last == 1)
        presenter.reset()
        #expect(windows.last == 0)
        #expect(activity.last == .some(nil))
    }

    @Test("At a countdown's end the presenter wakes by itself: the window loses it and the Island says Ready")
    func wakesAtTheEnd() async throws {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5)
        var windows: [Int] = []
        var activity: [IslandCountdown?] = []
        presenter.onWindow = { list, _ in windows.append(list.count) }
        presenter.onActivity = { countdown, _, _ in activity.append(countdown) }
        let uptime = ProcessInfo.processInfo.systemUptime
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 100.3, sourceTime: 100)],
                                             revision: 1, asOf: 100, asOfUptime: uptime))
        #expect(activity.last??.isAlert == true, "in its last ten seconds")
        for _ in 0..<200 where windows.last != 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(windows == [1, 0])
        let ready = try #require(activity.last ?? nil)
        #expect(ready.readyUntil != nil && ready.portalEnds.isEmpty)
        presenter.reset()
    }

    /// The simulator run woke 0.59 s late for a 10 s sleep:
    /// the task's default tolerance grows with the sleep, so a countdown
    /// minutes away would get its orange, its alert and its Ready seconds late.
    @Test("The presenter wakes on time for a moment ten seconds away, not by a tolerance that grows with the wait")
    func wakesOnTime() async throws {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5)
        var windowTimes: [Date] = []
        presenter.onWindow = { _, _ in windowTimes.append(Date()) }
        let uptime = ProcessInfo.processInfo.systemUptime
        let end = Date().addingTimeInterval(10)
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .drone, endTime: 110, sourceTime: 100)],
                                             revision: 1, asOf: 100, asOfUptime: uptime))
        for _ in 0..<1300 where windowTimes.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let ended = try #require(windowTimes.dropFirst().first)
        #expect(ended.timeIntervalSince(end) >= 0, "never early")
        #expect(ended.timeIntervalSince(end) < 0.25, "\(ended.timeIntervalSince(end)) s late")
        presenter.reset()
    }

    @Test("During a hack the presenter tells the Live Activity nothing, and after it once, with the alert")
    func holdsDuringHack() async throws {
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5)
        var activity: [(IslandCountdown?, ActivityAlert?)] = []
        presenter.onActivity = { countdown, _, alert in activity.append((countdown, alert)) }
        presenter.setFrame(hackRunning: true, busy: true)
        let uptime = ProcessInfo.processInfo.systemUptime
        // Ending in 5.2 s: its reminder is due 0.2 s from now, within the hack.
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 105.2, sourceTime: 100)],
                                             revision: 1, asOf: 100, asOfUptime: uptime))
        try await Task.sleep(for: .milliseconds(600))
        #expect(activity.isEmpty, "\(activity.count) updates during the hack")
        presenter.setFrame(hackRunning: false, busy: false)
        #expect(activity.count == 1)
        #expect(activity.first?.1 == .shortCooldown(secondsBefore: 5), "the held alert")
        #expect(activity.first?.0?.portalEnds.count == 1)
        presenter.reset()
    }
}

/// A field report: after a hack and its gear reading the
/// Live Activity went back to the finished hack's Glyphs. Built as the
/// controller builds every content, from the snapshots in order.
@Suite("The Live Activity after a hack")
struct ActivityAfterHackTests {
    private static let session = CaptureSessionID(rawValue: 1)
    private let countdown = IslandCountdown(portalEnds: [Date(timeIntervalSinceReferenceDate: 800_000_118)],
                                            droneEnd: nil)

    private func snapshot(_ state: TrackingState, hack: Int = 1, slots: Int = 4, inputSlot: Int? = nil,
                          gear: GearDropDisplay? = nil, hackOver: Bool) -> GlyphDisplaySnapshot {
        let names = ["see", "truth", "see", "future"]
        return GlyphDisplaySnapshot(
            captureSessionID: Self.session, hackID: hack, revision: 1, liveness: .live, state: state,
            phaseSource: .none, acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 10,
            expectedSlotCount: slots > 0 ? 4 : nil,
            slots: (0..<slots).map { SlotObservation(index: $0, status: .confirmed, glyph: GlyphID(names[$0])) },
            currentSlotIndex: nil, inputSlotIndex: inputSlot, inputSlotObservedTime: inputSlot.map { _ in 5 },
            slotCountConflict: false, isFrozen: state == .input, provisionalGlyph: nil,
            provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "", gear: gear,
            hackOver: hackOver)
    }

    private func content(_ snapshot: GlyphDisplaySnapshot, countdown: IslandCountdown?) -> GlyphActivityContentState {
        var state = GlyphActivityContentState(snapshot, table: nil, atUptime: 10)
        state.countdown = countdown
        return state
    }

    @Test("Result panel, gear panels, the gear read and a late reading never bring the finished hack's Glyphs back",
          arguments: [false, true])
    func finishedHackStaysGone(withCountdown: Bool) throws {
        let countdown = withCountdown ? self.countdown : nil
        let waiting = content(.waiting(sessionID: Self.session, liveness: .live, acceptance: .trackingSequence),
                              countdown: countdown)
        let during = content(snapshot(.input, inputSlot: 2, hackOver: false), countdown: countdown)
        #expect(during.mainContent == .hack && during.slots.count == 4)
        #expect(!during.compactShowsCountdown)

        func gear(_ state: GearDropDisplay.State) -> GearDropDisplay {
            GearDropDisplay(state: state, hackID: 1, itemCount: state == .read ? 9 : nil, waitingCount: 1)
        }
        let after: [(String, GlyphDisplaySnapshot)] = [
            ("result panel, input retained", snapshot(.input, inputSlot: 2, hackOver: true)),
            ("result panel", snapshot(.interrupted, hackOver: true)),
            ("waiting for gear", snapshot(.interrupted, gear: gear(.waiting), hackOver: true)),
            ("gear panel read", snapshot(.interrupted, gear: gear(.reading), hackOver: true)),
            ("gear read", snapshot(.interrupted, gear: gear(.read), hackOver: true)),
            ("gear status gone", snapshot(.interrupted, hackOver: true)),
            ("late gear reading", snapshot(.interrupted, gear: gear(.reading), hackOver: true)),
            ("map", snapshot(.interrupted, hackOver: true))
        ]
        for (label, step) in after {
            let state = content(step, countdown: countdown)
            #expect(state.slots.isEmpty && state.upcoming.isEmpty, "\(label): the finished hack's Glyphs")
            #expect(IslandProgress(state).marks.isEmpty, "\(label): the finished hack's progress ring")
            #expect(state.expectedSlotCount == nil, "\(label)")
            if step.gear == nil {
                #expect(state.mainContent == waiting.mainContent, "\(label): \(state.mainContent)")
                #expect(state.compactKey == waiting.compactKey, "\(label): \(state.compactKey)")
                #expect(state.compactShowsCountdown == withCountdown, "\(label)")
            } else {
                #expect(state.mainContent == .hack, "\(label): the gear status, as while gear is read")
            }
        }
        // The next hack's first Glyph brings the Glyphs back: that Glyph and
        // the three slots still to come.
        let next = content(snapshot(.presenting, hack: 2, slots: 1, hackOver: false), countdown: countdown)
        #expect(next.mainContent == .hack && next.slots.count == 4)
        #expect(next.slots.first?.provenance == .observed && next.slots.dropFirst().allSatisfy { $0.provenance != .observed })
        #expect(!next.compactShowsCountdown)
    }
}

@Suite("Next hack countdown in the floating window")
struct CountdownWindowTests {
    @Test("Both kinds have a symbol on this system, and they differ")
    func symbols() throws {
        let symbols = GlyphFrameFactory.countdownSymbols(color: GlyphDisplayRenderer.Palette().background)
        let portal = try #require(symbols[.portal])
        let drone = try #require(symbols[.drone])
        #expect(portal.width > 40 && drone.width > 40)
        #expect(portal.dataProvider?.data != drone.dataProvider?.data)
    }

    @MainActor
    @Test("The window's frame draws the countdown in the style chosen, during a hack too, and none with the setting off")
    func frames() throws {
        struct Frame {
            let rowBytes: Int
            let bytes: [UInt8]

            /// The standard canvas, 1280 x 128 pixels at 2x: its row of tiles
            /// starts 10.12 units, 20.24 pixels, in from every edge.
            var tiles: [UInt8] {
                (21..<107).flatMap { y in bytes[(y * rowBytes + 21 * 4)..<(y * rowBytes + 1259 * 4)] }
            }
        }
        func frame(_ snapshot: GlyphDisplaySnapshot, _ countdown: WindowCountdown?,
                   _ style: FloatingCountdownStyle? = nil) throws -> Frame {
            let factory = GlyphFrameFactory(table: nil)
            let buffer = try #require(style.map {
                factory.makePixelBuffer(snapshot, atUptime: 1, windowWidth: nil, countdown: countdown, style: $0)
            } ?? factory.makePixelBuffer(snapshot, atUptime: 1, windowWidth: nil, countdown: countdown))
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
            let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
            return Frame(rowBytes: rowBytes,
                         bytes: Array(UnsafeBufferPointer(start: base, count: rowBytes * CVPixelBufferGetHeight(buffer))))
        }
        let countdown = WindowCountdown(portalSeconds: [40, 150], droneSeconds: 3000)
        // The colour style changes nothing during a hack but the last ten
        // seconds.
        let alert = WindowCountdown(portalSeconds: [8], droneSeconds: nil)
        let waiting = GlyphDisplaySnapshot.waiting(sessionID: CaptureSessionID(rawValue: 1), liveness: .live,
                                                   acceptance: .trackingSequence)
        let input = GlyphDisplaySnapshot(
            captureSessionID: CaptureSessionID(rawValue: 1), hackID: 1, revision: 1, liveness: .live,
            state: .input, phaseSource: .inputTimer, acceptance: .trackingSequence, sourceFrameTime: 1,
            evidenceArrivalUptime: 1, expectedSlotCount: 1, slots: [], currentSlotIndex: nil,
            inputSlotIndex: 0, slotCountConflict: false, isFrozen: false, provisionalGlyph: nil,
            provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "")
        let plainWaiting = try frame(waiting, nil), plainInput = try frame(input, nil)
        var pictures: Set<[UInt8]> = []
        for style in FloatingCountdownStyle.allCases {
            let between = try frame(waiting, countdown, style)
            #expect(between.bytes != plainWaiting.bytes, "\(style) between hacks")
            pictures.insert(between.bytes)
            let shown = try frame(input, style == .colour ? alert : countdown, style)
            #expect(shown.bytes != plainInput.bytes, "\(style) during input")
            if !style.drawsBadge {
                #expect(shown.tiles == plainInput.tiles, "\(style): the tiles stay as they were")
            }
        }
        #expect(pictures.count == FloatingCountdownStyle.allCases.count, "each style draws its own picture")
        #expect(try frame(waiting, countdown).bytes == frame(waiting, countdown, .borderAndBadge).bytes,
                "the factory's own style is the border and badge")

        // With the setting off the window is told of no countdown, and draws none.
        let presenter = HackCountdownPresenter(isEnabled: true, lead: 5)
        var delivered: [PlacedCountdown]?
        presenter.onWindow = { list, _ in delivered = list }
        presenter.receive(HackCountdownState(countdowns: [HackCountdown(kind: .portal, endTime: 218, sourceTime: 100)],
                                             revision: 1, asOf: 100,
                                             asOfUptime: ProcessInfo.processInfo.systemUptime))
        #expect(delivered?.count == 1)
        presenter.isEnabled = false
        let off = try #require(delivered)
        #expect(off.isEmpty)
        presenter.reset()
        #expect(WindowCountdown(off, at: Date()) == nil)
        for style in FloatingCountdownStyle.allCases {
            #expect(try frame(waiting, WindowCountdown(off, at: Date()), style).bytes == plainWaiting.bytes,
                    "\(style) with the setting off")
        }
    }

    @Test("Settings shows each style on the window between hacks, a portal's clock and two more")
    func settingsExample() throws {
        let countdown = try #require(CountdownStyleExample.countdown)
        #expect(countdown.clockKind == .portal && countdown.othersRunning == 2 && !countdown.isAlert)
        let canvas = PiPCanvasConfiguration.standard
        func pixels(_ picture: CGImage?) throws -> Data {
            let picture = try #require(picture)
            #expect(picture.width == canvas.pixelWidth && picture.height == canvas.pixelHeight)
            let data = try #require(picture.dataProvider?.data)
            return data as Data
        }
        var pictures: Set<Data> = []
        for style in FloatingCountdownStyle.allCases {
            pictures.insert(try pixels(CountdownStyleExample.picture(style, canvas: canvas, uptime: 1)))
        }
        #expect(pictures.count == FloatingCountdownStyle.allCases.count, "each style looks different")
        let plain = try pixels(GlyphDisplayRenderer(table: nil).image(
            CountdownStyleExample.snapshot(), canvas: canvas, atUptime: 1, windowWidth: nil))
        #expect(!pictures.contains(plain), "the countdown is drawn")
    }
}
