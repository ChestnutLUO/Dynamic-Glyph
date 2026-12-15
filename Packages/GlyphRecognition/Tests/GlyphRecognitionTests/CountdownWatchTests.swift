import Foundation
import Testing
@testable import GlyphRecognition

@Suite("Countdown watches")
struct CountdownWatchTests {
    /// The times a banner shown from `start` to `end` is read, at 20 Hz,
    /// with `outcome` deciding each read: seconds, and whether it confirmed.
    static func reads(_ watch: inout CooldownBannerWatch, from start: Double, to end: Double,
                      outcome: (Double) -> (seconds: Int?, confirms: Bool, other: Bool)) -> [Double] {
        var times: [Double] = []
        var time = start
        while time < end {
            if watch.wantsRead(present: true, at: time) {
                watch.didSubmit(at: time)
                times.append(time)
                let read = outcome(time)
                if read.other { watch.didReadOtherText() } else { watch.didRead(seconds: read.seconds, confirms: read.confirms) }
            }
            time += 0.05
        }
        return times
    }

    @Test("A message is read until two reads agree, then once a second while the banner stays")
    func banner() {
        var watch = CooldownBannerWatch()
        var count = 0
        let times = Self.reads(&watch, from: 0, to: 3) { _ in
            count += 1
            return (118, count == 2, false)
        }
        #expect(times.map { ($0 * 100).rounded() / 100 } == [0, 0.05, 1.05, 2.05])
        let absent = watch.wantsRead(present: false, at: 3.1)
        #expect(!absent)
        let returned = watch.wantsRead(present: true, at: 3.7)
        #expect(returned, "back after half a second: a new appearance, read at once")
    }

    @Test("A recheck that finds another number reads the new message at the lane's pace")
    func newMessage() {
        var watch = CooldownBannerWatch()
        var count = 0
        let times = Self.reads(&watch, from: 0, to: 2.5) { time in
            count += 1
            // 91 twice, then the banner says 93 from 1 s on.
            return time < 1 ? (91, count == 2, false) : (93, count == 4, false)
        }
        #expect(times.map { ($0 * 100).rounded() / 100 } == [0, 0.05, 1.05, 1.1, 2.1])
    }

    @Test("Unreadable reads fall back to a read a second; other text and the appearance cap end the reads")
    func limits() {
        var unreadable = CooldownBannerWatch()
        let slow = Self.reads(&unreadable, from: 0, to: 30) { _ in (nil, false, false) }
        #expect(slow.count == CooldownBannerWatch.readsPerAppearance)
        #expect(slow.prefix(5).map { ($0 * 100).rounded() / 100 } == [0, 0.05, 0.1, 0.15, 1.15])
        var other = CooldownBannerWatch()
        let once = Self.reads(&other, from: 0, to: 3) { _ in (nil, false, true) }
        #expect(once == [0])
    }

    /// The times a banner shown from `start` to `end` is read, at 20 Hz,
    /// when every read finds `text`: clear text with a digit, no cooldown.
    static func reads(_ watch: inout CooldownBannerWatch, from start: Double, to end: Double,
                      text: (Double) -> String) -> [Double] {
        var times: [Double] = []
        var time = start
        while time < end {
            if watch.wantsRead(present: true, at: time) {
                watch.didSubmit(at: time)
                times.append(time)
                watch.didReadTextWithDigits(text(time))
            }
            time += 0.05
        }
        return times.map { ($0 * 100).rounded() / 100 }
    }

    @Test("The same text that is no cooldown, read twice in a row, ends the banner's reads, and again when it comes back")
    func repeatedText() {
        // A counter the detector took for a banner reads the same each time.
        var watch = CooldownBannerWatch()
        let first = Self.reads(&watch, from: 0, to: 3) { _ in "010bounties" }
        #expect(first == [0, 0.05])
        // Away for more than the appearance gap and back: its first read
        // repeats the last one, so that one read is all it gets.
        let back = Self.reads(&watch, from: 4, to: 7) { _ in "010bounties" }
        #expect(back == [4])
        // Text that changes from read to read keeps the old pace.
        var changing = CooldownBannerWatch()
        let changingTimes = Self.reads(&changing, from: 0, to: 3) { "\(Int($0 * 20))" }
        #expect(changingTimes == [0, 0.05, 0.1, 0.15, 1.15, 2.15])
        // A capture that starts over forgets the text.
        watch.reset()
        let afterReset = Self.reads(&watch, from: 10, to: 12) { _ in "010bounties" }
        #expect(afterReset == [10, 10.05])
    }

    @Test("Only reads in a row count: a cooldown or an unclear read between the two keeps the banner read")
    func interruptedRepeat() {
        let text = "agent7"
        var watch = CooldownBannerWatch()
        var wanted: [Bool] = []
        wanted.append(watch.wantsRead(present: true, at: 0))
        watch.didSubmit(at: 0)
        watch.didReadTextWithDigits(text)
        wanted.append(watch.wantsRead(present: true, at: 0.05))
        watch.didSubmit(at: 0.05)
        watch.didRead(seconds: 134, confirms: false)
        wanted.append(watch.wantsRead(present: true, at: 0.1))
        watch.didSubmit(at: 0.1)
        watch.didReadTextWithDigits(text)
        // A read of 134 came between the two.
        wanted.append(watch.wantsRead(present: true, at: 0.15))
        watch.didSubmit(at: 0.15)
        watch.didRead(seconds: nil, confirms: false)
        wanted.append(watch.wantsRead(present: true, at: 1.15))
        watch.didSubmit(at: 1.15)
        watch.didReadTextWithDigits(text)
        // An unclear read came between the two.
        wanted.append(watch.wantsRead(present: true, at: 2.15))
        #expect(wanted == [true, true, true, true, true, true])
    }

    // Pink cell grids for the drone view's timer box.
    /// `0:00`: ten cells on.
    static let zero: UInt64 = 0b11_1111_1111
    /// A countdown: twelve cells, none shared with `zero`.
    static let countdown: UInt64 = 0b1111_1111_1111 << 16
    /// `zero` in mid-slide: seven of its cells not yet in place.
    static let zeroMoving: UInt64 = zero ^ 0b111_1111

    /// Drives a drone view watch over frames `step` apart from `start` to
    /// `end`: `screen` gives each frame's label and pink cells, `outcome`
    /// each read's outcome and, when it checked the footer, the verdict.
    /// Returns each read's time and whether it checked the footer.
    static func droneReads(_ watch: inout DroneViewWatch, from start: Double, to end: Double, step: Double = 0.25,
                           screen: (Double) -> (label: Bool, cells: UInt64?),
                           outcome: (Double) -> (DroneViewWatch.Outcome, footer: Bool)) -> [String] {
        var reads: [String] = []
        var frame = 0
        while start + Double(frame) * step <= end + 1e-9 {
            let time = start + Double(frame) * step
            frame += 1
            let look = watch.look(at: time, labelShown: { screen(time).label }, cells: { screen(time).cells })
            guard look.reads else { continue }
            watch.didSubmit(at: time, checksFooter: look.checksFooter)
            let (result, footer) = outcome(time)
            watch.didRead(result, footer: look.checksFooter ? footer : nil, sourceTime: time)
            reads.append(String(format: "%.2f", time) + (look.checksFooter ? " footer" : ""))
        }
        return reads
    }

    @Test("The drone view is not read in its first second, nor while the box moves; the first read checks the footer")
    func droneOpening() {
        var still = DroneViewWatch()
        let reads = Self.droneReads(&still, from: 0, to: 4, screen: { _ in (true, Self.zero) },
                                    outcome: { _ in (.ready, true) })
        #expect(reads == ["1.00 footer"], "0:00 stops the reads")

        var sliding = DroneViewWatch()
        let late = Self.droneReads(&sliding, from: 0, to: 4,
                                   screen: { time in (true, abs(time - 1.0) < 0.01 ? Self.zeroMoving : Self.zero) },
                                   outcome: { _ in (.ready, true) })
        #expect(late == ["1.50 footer"], "each look beside the moved one differs by seven cells")
    }

    @Test("An empty box is never read; a countdown appearing is read twice half a second apart, then the view is settled")
    func droneMove() {
        var watch = DroneViewWatch()
        var paces: [Double: Bool] = [:]
        var settles = false
        var frame = 0
        var reads: [String] = []
        while Double(frame) * 0.25 <= 6 {
            let time = Double(frame) * 0.25
            frame += 1
            let cells: UInt64 = time < 3 ? 1 : Self.countdown
            let look = watch.look(at: time, labelShown: { true }, cells: { cells })
            paces[time] = look.wantsPace
            guard look.reads else { continue }
            watch.didSubmit(at: time, checksFooter: look.checksFooter)
            watch.didRead(.countdown(settles: settles), footer: look.checksFooter ? true : nil, sourceTime: time)
            settles = true
            reads.append(String(format: "%.2f", time) + (look.checksFooter ? " footer" : ""))
        }
        #expect(reads == ["3.25 footer", "3.75"])
        #expect(paces[2.75] == false, "an empty box asks for nothing")
        #expect(paces[3.0] == true && paces[3.25] == true && paces[3.5] == true, "full pace until it is read")
        #expect(paces[4.0] == false, "settled")
    }

    @Test("Three reads without a value stop the reads until the box changes by more than five cells")
    func droneRetries() {
        var watch = DroneViewWatch()
        let fourMoved = Self.zero ^ 0b1111
        let reads = Self.droneReads(&watch, from: 0, to: 6, screen: { time in
            (true, time < 3 ? Self.zero : time < 4 ? fourMoved : Self.countdown)
        }, outcome: { time in (time < 4 ? .noValue : .countdown(settles: false), true) })
        #expect(reads == ["1.00 footer", "1.50", "2.00", "4.25", "4.75", "5.25", "5.75"])
    }

    @Test("A footer that is not the drone view's ends the reads until the label has been gone over a second")
    func droneFooter() {
        var watch = DroneViewWatch()
        let reads = Self.droneReads(&watch, from: 0, to: 7, screen: { time in
            (time < 3 || time >= 4.5, Self.countdown)
        }, outcome: { time in (.countdown(settles: true), time > 4) })
        #expect(reads == ["1.00 footer", "5.50 footer"])
    }

    @Test("The label is looked at twice a second until it shows, and the box only while it shows")
    func droneSighting() {
        var watch = DroneViewWatch()
        var labels = 0, boxes = 0
        for frame in 0...40 {
            _ = watch.look(at: Double(frame) * 0.05, labelShown: { labels += 1; return false },
                           cells: { boxes += 1; return Self.zero })
        }
        #expect(labels == 5 && boxes == 0)
        _ = watch.look(at: 2.5, labelShown: { labels += 1; return true }, cells: { boxes += 1; return Self.zero })
        _ = watch.look(at: 2.55, labelShown: { labels += 1; return true }, cells: { boxes += 1; return Self.zero })
        #expect(labels == 7 && boxes == 2, "every look once the label shows")
    }

    @Test("A read that checks the footer holds the next back until its verdict or for two seconds; an old read is ignored")
    func droneFooterPending() {
        var watch = DroneViewWatch()
        var reads: [String] = []
        for frame in 0...16 {
            let time = Double(frame) * 0.25
            let look = watch.look(at: time, labelShown: { true }, cells: { Self.countdown })
            guard look.reads else { continue }
            watch.didSubmit(at: time, checksFooter: look.checksFooter)
            reads.append(String(format: "%.2f", time) + (look.checksFooter ? " footer" : ""))
        }
        #expect(reads == ["1.00 footer", "3.00 footer"], "no verdict ever came")

        watch.didRead(.ready, footer: true, sourceTime: -1)
        let afterOld = watch.look(at: 4.25, labelShown: { true }, cells: { Self.countdown })
        #expect(afterOld.wantsPace, "a read from before the appearance stops nothing")
    }
}
