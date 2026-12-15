import Foundation
import Testing
import GlyphRecognition

/// Show on the Island (`IslandDisplayMode`). "Countdown only" keeps a running
/// hack's Glyphs off the Dynamic Island while the floating window is open;
/// the Lock Screen keeps them, and results and gear status stay in both
/// modes. Every content is built as the controller builds it
/// (`ActivityContentOptions.content`), from snapshots in order.
@Suite("Show on the Island")
struct IslandDisplayModeTests {
    static let session = CaptureSessionID(rawValue: 1)
    static let end = Date(timeIntervalSinceReferenceDate: 800_000_118)
    static let countdown = IslandCountdown(portalEnds: [end, end.addingTimeInterval(60)],
                                           droneEnd: end.addingTimeInterval(1500))
    static let table = GlyphTable(entries: Dictionary(uniqueKeysWithValues: [
        ("see", "038"), ("truth", "4a9"), ("future", "27"),
    ].compactMap { name, walk in GlyphPath(encoded: walk).map { (GlyphID(name), $0) } }))

    /// A four-slot hack in `state`: the first `read` slots read, the player on
    /// `inputSlot` during input.
    static func snapshot(_ state: TrackingState, read: Int = 4, inputSlot: Int? = nil,
                         gear: GearDropDisplay? = nil, hackOver: Bool) -> GlyphDisplaySnapshot {
        let names = ["see", "truth", "see", "future"]
        return GlyphDisplaySnapshot(
            captureSessionID: session, hackID: 1, revision: 1, liveness: .live, state: state,
            phaseSource: .none, acceptance: .trackingSequence, sourceFrameTime: 5, evidenceArrivalUptime: 10,
            expectedSlotCount: 4,
            slots: (0..<4).map { index in
                index < read ? SlotObservation(index: index, status: .confirmed, glyph: GlyphID(names[index]))
                    : SlotObservation(index: index)
            },
            currentSlotIndex: nil, inputSlotIndex: inputSlot, inputSlotObservedTime: inputSlot.map { _ in 5 },
            slotCountConflict: false, isFrozen: state == .input, provisionalGlyph: nil,
            provisionalExtensionCount: 0, outlook: .unavailable, calibrationSummary: "", gear: gear,
            hackOver: hackOver)
    }

    static func gear(_ state: GearDropDisplay.State) -> GearDropDisplay {
        GearDropDisplay(state: state, hackID: state == .watching ? nil : 1,
                        itemCount: [.read, .partial, .watching].contains(state) ? 9 : nil,
                        waitingCount: state == .waiting ? 1 : 0)
    }

    /// The moments of a hack, from its command screen to the game lost in
    /// the middle of it.
    static let hack: [(String, GlyphDisplaySnapshot)] = [
        ("command", snapshot(.command, read: 0, hackOver: false)),
        ("presenting", snapshot(.presenting, read: 2, hackOver: false)),
        ("input", snapshot(.input, inputSlot: 1, hackOver: false)),
        ("lost mid-hack", snapshot(.interrupted, hackOver: false)),
    ]

    /// After the hack: its completion and result screens and every gear
    /// status, and gear-only capture.
    static let afterHack: [(String, GlyphDisplaySnapshot)] = [
        ("complete", snapshot(.completed, hackOver: true)),
        ("result panel", snapshot(.interrupted, hackOver: true)),
        ("waiting for gear", snapshot(.interrupted, gear: gear(.waiting), hackOver: true)),
        ("reading gear", snapshot(.interrupted, gear: gear(.reading), hackOver: true)),
        ("gear read", snapshot(.interrupted, gear: gear(.read), hackOver: true)),
        ("gear partly read", snapshot(.interrupted, gear: gear(.partial), hackOver: true)),
        ("gear not read", snapshot(.interrupted, gear: gear(.notRead), hackOver: true)),
        ("before any hack", .waiting(sessionID: session, liveness: .live, acceptance: .trackingSequence)),
        ("gear-only capture", snapshot(.inactive, read: 0, gear: gear(.watching), hackOver: true)),
    ]

    static func content(_ snapshot: GlyphDisplaySnapshot, _ mode: IslandDisplayMode = .standard,
                        windowOpen: Bool = false, countdown: IslandCountdown? = nil,
                        at uptime: Double = 10) -> GlyphActivityContentState {
        ActivityContentOptions(countdown: countdown, islandDisplayMode: mode, floatingWindowOpen: windowOpen)
            .content(snapshot, table: table, atUptime: uptime)
    }

    static func json(_ state: GlyphActivityContentState) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(state), as: UTF8.self)
    }

    @Test("Glyphs and countdown is the default, and Countdown only applies only while the floating window is open")
    func appliesWhileWindowOpen() {
        #expect(IslandDisplayMode.standard == .glyphsAndCountdown)
        #expect(IslandDisplayMode.allCases == [.glyphsAndCountdown, .countdownOnly])
        #expect(ActivityContentOptions().islandDisplayMode == .glyphsAndCountdown)
        #expect(!IslandDisplayMode.glyphsAndCountdown.hidesGlyphs(floatingWindowOpen: false))
        #expect(!IslandDisplayMode.glyphsAndCountdown.hidesGlyphs(floatingWindowOpen: true))
        #expect(!IslandDisplayMode.countdownOnly.hidesGlyphs(floatingWindowOpen: false))
        #expect(IslandDisplayMode.countdownOnly.hidesGlyphs(floatingWindowOpen: true))
    }

    /// The content as the controller built it before the setting existed:
    /// the snapshot's, the countdown and the animation choice set on it.
    @Test("Glyphs and countdown, and Countdown only with the window closed, leave every content as it was")
    func defaultUnchanged() throws {
        for (label, step) in Self.hack + Self.afterHack {
            for countdown in [nil, Self.countdown] {
                var before = GlyphActivityContentState(step, table: Self.table, atUptime: 10)
                before.countdown = countdown
                for (mode, open) in [(IslandDisplayMode.glyphsAndCountdown, false), (.glyphsAndCountdown, true),
                                     (.countdownOnly, false)] {
                    let state = Self.content(step, mode, windowOpen: open, countdown: countdown)
                    let name = "\(label), \(mode), window \(open ? "open" : "closed"), countdown \(countdown != nil)"
                    #expect(state == before, "\(name)")
                    #expect(state.islandCountdownOnly == nil, "\(name)")
                    #expect(state.islandContent == state, "\(name)")
                    #expect(try Self.json(state) == Self.json(before), "\(name)")
                    #expect(state.semanticKey == before.semanticKey, "\(name)")
                    #expect(state.compactKey == before.compactKey, "\(name)")
                }
            }
        }
    }

    @Test("Countdown only, window open: during a hack the Island shows no tile, ring or counter; the countdown when one runs, otherwise the floating window line")
    func hidesTheHack() throws {
        let between = Self.snapshot(.interrupted, hackOver: true)
        for (label, step) in Self.hack {
            for countdown in [nil, Self.countdown] {
                let state = Self.content(step, .countdownOnly, windowOpen: true, countdown: countdown)
                let name = "\(label), countdown \(countdown != nil)"
                #expect(state.islandCountdownOnly == true, "\(name)")
                #expect(state.islandHidesHack, "\(name)")
                #expect(!state.glyphsInFloatingWindow, "\(name): the content sent carries no Island marker")
                var provisional = state
                provisional.isProvisional = true
                for island in [state.islandContent, provisional.islandContent] {
                    #expect(island.glyphsInFloatingWindow, "\(name): the Island knows a hidden hack runs")
                    #expect(island.slots.isEmpty && island.upcoming.isEmpty && island.inputSlotNumber == nil,
                            "\(name)")
                    #expect(island.expectedSlotCount == nil && !island.indicatorsObstructed, "\(name)")
                    #expect(IslandProgress(island).marks.isEmpty, "\(name): the slot ring")
                    #expect(IslandProgress(island).centre == .waiting(provisional: false), "\(name): the idle mark")
                    #expect(island.statusTone == StatusTone.idle.rawValue, "\(name): no phase colour on the keyline")
                    // What the Island shows between hacks with the same countdown.
                    let after = Self.content(between, countdown: countdown)
                    #expect(island.statusTone == after.statusTone, "\(name)")
                    if let countdown {
                        #expect(island.mainContent == .countdown(countdown), "\(name)")
                        #expect(island.compactShowsCountdown, "\(name)")
                        #expect(island.mainContent == after.mainContent, "\(name)")
                        #expect(island.compactShowsCountdown == after.compactShowsCountdown, "\(name)")
                        #expect(IslandProgress(island) == IslandProgress(after), "\(name)")
                    } else {
                        #expect(island.mainContent == .glyphsInFloatingWindow, "\(name)")
                        #expect(!island.compactShowsCountdown, "\(name)")
                    }
                }
            }
        }
    }

    @Test("The floating window line is only for a hack the Island leaves out with nothing counting down; never in the content sent")
    func floatingWindowLineOnlyThen() {
        let midHackGear = ("gear while the hack's screen is lost",
                           Self.snapshot(.interrupted, gear: Self.gear(.reading), hackOver: false))
        let hackLabels = Set(Self.hack.map(\.0))
        for (label, step) in Self.hack + Self.afterHack + [midHackGear] {
            for countdown in [nil, Self.countdown] {
                for mode in IslandDisplayMode.allCases {
                    for open in [false, true] {
                        let state = Self.content(step, mode, windowOpen: open, countdown: countdown)
                        let name = "\(label), \(mode), window \(open ? "open" : "closed"), countdown \(countdown != nil)"
                        let hidden = mode == .countdownOnly && open && !step.hackOver
                        #expect(!state.glyphsInFloatingWindow && state.mainContent != .glyphsInFloatingWindow,
                                "\(name): the Lock Screen's content")
                        #expect(state.islandContent.glyphsInFloatingWindow == hidden, "\(name)")
                        let line = hidden && countdown == nil && hackLabels.contains(label)
                        #expect((state.islandContent.mainContent == .glyphsInFloatingWindow) == line, "\(name)")
                    }
                }
            }
        }
    }

    @Test("The Island's marker is never encoded: the content keeps exactly its keys, and decodes without it")
    func markerNeverSent() throws {
        let frame = Self.snapshot(.input, inputSlot: 1, gear: Self.gear(.reading), hackOver: false)
        var full = Self.content(frame, .countdownOnly, windowOpen: true)
        full.countdown = IslandCountdown(portalEnds: (0..<4).map { Self.end.addingTimeInterval(Double($0) * 60) },
                                         portalsBeyond: 2, droneEnd: Self.end.addingTimeInterval(1500),
                                         isAlert: true)
        // Content never has all of these at once; the stored fields can, for
        // the keys.
        full.readyUntil = Self.end
        full.indicatorsObstructed = true
        full.hackOver = false
        full.gear = Self.gear(.reading)
        let island = full.islandContent
        #expect(island.glyphsInFloatingWindow)
        let json = try Self.json(island)
        #expect(!json.contains("glyphsInFloatingWindow"))
        let decoded = try JSONDecoder().decode(GlyphActivityContentState.self, from: Data(json.utf8))
        #expect(!decoded.glyphsInFloatingWindow)
        // Every key the content had before the marker, each present here.
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(full)) as? [String: Any]
        #expect(Set(object?.keys.map { $0 } ?? []) == [
            "slots", "phase", "statusLine", "predictionState", "candidateCount", "expectedSlotCount", "upcoming",
            "inputSlotNumber", "indicatorsObstructed", "statusTone", "hackID", "revision", "isProvisional",
            "animatesUpdates", "gear", "portalEnds", "portalsBeyond", "droneEnd", "readyUntil", "countdownAlert",
            "hackOver", "islandCountdownOnly",
        ])
    }

    @Test("Countdown only, window open: the Lock Screen's content is the full hack, as in the default")
    func lockScreenKeepsEverything() throws {
        for (label, step) in Self.hack {
            for countdown in [nil, Self.countdown] {
                let state = Self.content(step, .countdownOnly, windowOpen: true, countdown: countdown)
                let plain = Self.content(step, countdown: countdown)
                var lockScreen = state
                lockScreen.islandCountdownOnly = nil
                #expect(lockScreen == plain, "\(label)")
                #expect(state.mainContent == .hack, "\(label): the Lock Screen draws the hack")
                #expect(state.slots.count == 4 && state.expectedSlotCount == 4, "\(label)")
                #expect(state.countdown == countdown, "\(label)")
            }
        }
        let input = Self.content(Self.snapshot(.input, inputSlot: 1, hackOver: false), .countdownOnly, windowOpen: true)
        #expect(input.upcoming.count == 2 && input.inputSlotNumber == 2, "the guidance is still carried")
    }

    @Test("Results and gear status are drawn as they are in both modes, window open or closed")
    func resultsAndGearKept() throws {
        let midHackGear = ("gear while the hack's screen is lost",
                           Self.snapshot(.interrupted, gear: Self.gear(.reading), hackOver: false))
        for (label, step) in Self.afterHack + [midHackGear] {
            for countdown in [nil, Self.countdown] {
                let plain = Self.content(step, countdown: countdown)
                for mode in IslandDisplayMode.allCases {
                    for open in [false, true] {
                        let state = Self.content(step, mode, windowOpen: open, countdown: countdown)
                        let island = state.islandContent
                        let name = "\(label), \(mode), window \(open ? "open" : "closed"), countdown \(countdown != nil)"
                        #expect(island.mainContent == plain.mainContent, "\(name)")
                        #expect(island.compactShowsCountdown == plain.compactShowsCountdown, "\(name)")
                        #expect(island.gear == plain.gear && island.statusTone == plain.statusTone, "\(name)")
                        #expect(island.statusLine == plain.statusLine, "\(name)")
                        #expect(state.compactKey == plain.compactKey, "\(name)")
                        if step.hackOver {
                            #expect(island == state, "\(name): after the hack the Island's content is the content")
                        }
                    }
                }
            }
        }
    }

    /// The controller re-offers its last frame when the window opens or
    /// closes (`GlyphActivityController.floatingWindowOpen`), through the
    /// same schedule as every frame.
    @Test("The window closing mid-hack brings the Glyphs back with the next update, and reopening hides them again")
    func windowTransitions() throws {
        typealias Schedule = ActivityUpdateSchedule<GlyphActivityContentState>
        var options = ActivityContentOptions(countdown: Self.countdown, islandDisplayMode: .countdownOnly,
                                             floatingWindowOpen: true)
        var schedule = Schedule()
        let frame = Self.snapshot(.input, inputSlot: 1, hackOver: false)
        let hidden = options.content(frame, table: Self.table, atUptime: 10)
        schedule.didSend(key: hidden.semanticKey, at: 10)
        #expect(hidden.islandContent.slots.isEmpty)
        #expect(schedule.offer(hidden, key: hidden.semanticKey, freshUntil: 13, at: 10.2, pace: .input) == nil,
                "the same frame again sends nothing")

        // Closed from its own controls, dismissed in the game, or failed to open.
        options.floatingWindowOpen = false
        let shown = options.content(frame, table: Self.table, atUptime: 10.3)
        let closing = schedule.offer(shown, key: shown.semanticKey, freshUntil: 13, at: 10.3, pace: .input)
        let delay = try #require(closing, "the window closing is a change to send")
        #expect(delay <= Schedule.Pace.input.minimumInterval)
        let sentBack = schedule.take(at: 10.3 + delay)
        let back = try #require(sentBack)
        schedule.sendFinished()
        #expect(back.content.islandCountdownOnly == nil)
        #expect(back.content.islandContent.mainContent == .hack)
        #expect(back.content.islandContent.slots.count == 4 && back.content.islandContent.upcoming.count == 2)
        #expect(IslandProgress(back.content.islandContent).marks.count == 4)

        // Open again.
        options.floatingWindowOpen = true
        let again = options.content(frame, table: Self.table, atUptime: 10.8)
        let reopening = schedule.offer(again, key: again.semanticKey, freshUntil: 13, at: 10.8, pace: .input)
        let delayAgain = try #require(reopening, "the window opening again is a change to send")
        let sentHidden = schedule.take(at: 10.8 + delayAgain)
        let hiddenAgain = try #require(sentHidden)
        schedule.sendFinished()
        #expect(hiddenAgain.content.islandContent.slots.isEmpty)
        #expect(hiddenAgain.content.islandContent.mainContent == .countdown(try #require(Self.countdown)))

        // Between hacks the window changes nothing the Island draws: nothing is sent.
        let over = Self.snapshot(.interrupted, hackOver: true)
        let afterOpen = options.content(over, table: Self.table, atUptime: 12)
        schedule.didSend(key: afterOpen.semanticKey, at: 12)
        options.floatingWindowOpen = false
        let afterClosed = options.content(over, table: Self.table, atUptime: 13)
        #expect(schedule.offer(afterClosed, key: afterClosed.semanticKey, freshUntil: nil, at: 13) == nil)
        #expect(afterClosed.islandContent.mainContent == afterOpen.islandContent.mainContent)
    }

    /// The decision on skipping Glyph updates while the phone is unlocked:
    /// the Lock Screen presentation shows the Glyphs, and the app has no
    /// reliable, permission-free way to know when it can be seen, so Countdown only keeps
    /// sending every Glyph change, as the default does.
    @Test("Countdown only still sends every Glyph change, for the Lock Screen")
    func keepsSendingForTheLockScreen() throws {
        let frames = (1...4).map { Self.snapshot(.presenting, read: $0, hackOver: false) }
            + (0..<4).map { Self.snapshot(.input, inputSlot: $0, hackOver: false) }
            + [Self.snapshot(.completed, hackOver: true)]
        var sentByMode: [IslandDisplayMode: [GlyphActivityContentState]] = [:]
        for mode in IslandDisplayMode.allCases {
            var schedule = ActivityUpdateSchedule<GlyphActivityContentState>()
            var sent: [GlyphActivityContentState] = []
            for (index, frame) in frames.enumerated() {
                let now = 10 + Double(index)
                let state = Self.content(frame, mode, windowOpen: true, countdown: Self.countdown, at: 10)
                if let delay = schedule.offer(state, key: state.semanticKey, freshUntil: nil, at: now, pace: .input),
                   let update = schedule.take(at: now + delay) {
                    schedule.sendFinished()
                    sent.append(update.content)
                }
            }
            sentByMode[mode] = sent
        }
        let plain = try #require(sentByMode[.glyphsAndCountdown])
        let countdownOnly = try #require(sentByMode[.countdownOnly])
        #expect(plain.count == frames.count, "every frame changed what is shown")
        #expect(countdownOnly.count == plain.count, "Countdown only sends as many updates")
        for (hidden, full) in zip(countdownOnly, plain) {
            var lockScreen = hidden
            lockScreen.islandCountdownOnly = nil
            #expect(lockScreen == full, "the Lock Screen gets the same content")
        }
    }

    /// The countdown plan does not know the mode: during a hack it tells the
    /// Live Activity nothing in either, and a countdown read then appears
    /// with the update that ends the hack. Until then the Island keeps the
    /// countdown it had when the hack began.
    @Test("In either mode a countdown read during a hack sends nothing, and nothing after it when it ended in the hack")
    func countdownDuringHack() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func read(_ ends: [Double], at seconds: Double) -> HackCountdownState {
            HackCountdownState(countdowns: ends.map { HackCountdown(kind: .portal, endTime: 100 + $0, sourceTime: 90) },
                               revision: 1, asOf: 100 + seconds, asOfUptime: 5000 + seconds)
        }
        for mode in IslandDisplayMode.allCases {
            var plan = CountdownDisplayPlan(isEnabled: true, lead: 5)
            var options = ActivityContentOptions(islandDisplayMode: mode, floatingWindowOpen: true)
            let first = plan.receive(read([200], at: 0), nowUptime: 5000, now: start)
            let beforeHack = try #require(first.activity?.countdown)
            options.countdown = beforeHack

            var output = plan.setFrame(hackRunning: true, busy: true, at: start.addingTimeInterval(10))
            #expect(output.activity == nil, "\(mode)")
            // A portal read mid-hack, ending at 40 s: its reminder at 35 s,
            // its end and its Ready all fall inside the hack.
            output = plan.receive(read([200, 40], at: 20), nowUptime: 5020, now: start.addingTimeInterval(20))
            #expect(output.activity == nil, "\(mode): read during the hack")
            let hackEnd = start.addingTimeInterval(50)
            while let wake = output.nextWake, wake < hackEnd {
                output = plan.advance(to: wake)
                #expect(output.activity == nil, "\(mode): \(wake.timeIntervalSince(start)) s")
            }
            // Frames during the hack carry the countdown from before it.
            let during = options.content(Self.snapshot(.input, inputSlot: 2, hackOver: false), table: Self.table,
                                         atUptime: 10)
            #expect(during.countdown == beforeHack, "\(mode)")
            #expect(during.islandContent.mainContent == (mode == .countdownOnly ? .countdown(beforeHack) : .hack),
                    "\(mode)")

            output = plan.setFrame(hackRunning: false, busy: false, at: hackEnd)
            // The portal read mid-hack is over and its Ready with it; the
            // first countdown is as the Island last had it: nothing to send,
            // and no alert for a cooldown that has ended.
            #expect(output.activity == nil, "\(mode): nothing changed for the Island")
            let after = options.content(Self.snapshot(.interrupted, hackOver: true), table: Self.table, atUptime: 10)
            #expect(beforeHack.portalEnds == [start.addingTimeInterval(200)], "\(mode)")
            #expect(after.islandContent.mainContent == .countdown(beforeHack), "\(mode)")
            #expect(plan.advance(to: hackEnd.addingTimeInterval(0.5)).activity == nil, "\(mode): once")
        }
    }

    @Test("The flag costs under 30 bytes, and the fullest hack with a countdown stays under 2 KB of the 4 KB limit")
    func encodedSize() throws {
        let slot = GlyphActivityContentState.Slot(
            provenance: .observed, name: "advance", shape: "0123456789",
            inputCheck: InputCheckDisplay(verdict: .matched, expectedGlyph: "advance", sourceTime: 1000, attemptID: 1,
                                          showsSymbol: true))
        var full = Self.content(Self.snapshot(.input, inputSlot: 1, hackOver: false))
        full.slots = Array(repeating: slot, count: 5)
        full.upcoming = Array(repeating: slot, count: 2)
        full.statusLine = String(repeating: "x", count: 60)
        full.countdown = IslandCountdown(portalEnds: (0..<4).map { Self.end.addingTimeInterval(Double($0) * 37.123_456) },
                                         portalsBeyond: 12, droneEnd: Self.end.addingTimeInterval(3599.987_654),
                                         readyUntil: nil, isAlert: true)
        let without = try JSONEncoder().encode(full).count
        full.islandCountdownOnly = true
        let with = try JSONEncoder().encode(full).count
        #expect(with - without > 0 && with - without < 30, "the flag takes \(with - without) bytes")
        #expect(with < 2048, "the content takes \(with) bytes")
        #expect(try JSONDecoder().decode(GlyphActivityContentState.self, from: JSONEncoder().encode(full)) == full)
    }

    @Test("Content from an older build, without the flag, decodes and shows the Glyphs on the Island")
    func olderContentShowsGlyphs() throws {
        let payload = """
            {"slots":[{"provenance":"observed","name":"see","shape":"038"}],"phase":"input",
             "statusLine":"Your turn · draw the sequence","predictionState":"unavailable","candidateCount":0,
             "expectedSlotCount":1,"upcoming":[],"indicatorsObstructed":false,"statusTone":"drawing","hackID":1,
             "revision":1,"isProvisional":false,"animatesUpdates":false}
            """
        let older = try JSONDecoder().decode(GlyphActivityContentState.self, from: Data(payload.utf8))
        #expect(older.islandCountdownOnly == nil && !older.islandHidesHack)
        #expect(older.islandContent == older)
        #expect(older.islandContent.mainContent == .hack && older.islandContent.slots.count == 1)
    }
}
