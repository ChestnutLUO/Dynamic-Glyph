import Foundation
import GlyphRecognitionCxx
import Testing
@testable import GlyphRecognition

/// The Swift countdown model and its C++ twin, driven alike and compared
/// after every call.
@Suite("C++ countdown model")
struct CxxCountdownTests {
    enum Step {
        case read(CountdownRead)
        case expire(Double)
        case reset
    }

    /// Runs `steps` on both arms; returns where they first differ.
    static func mismatches(_ steps: [Step]) -> [String] {
        var swift = HackCountdownTracker()
        let cxx = CxxHackCountdownTracker()
        var found: [String] = []
        for (index, step) in steps.enumerated() {
            var probe = 0.0
            switch step {
            case .read(let read):
                let expected = swift.accept(read), actual = cxx.accept(read)
                if expected != actual { found.append("\(index) accept \(read): \(String(describing: expected)) against \(String(describing: actual))") }
                probe = read.sourceTime
            case .expire(let time):
                let expected = swift.expire(at: time), actual = cxx.expire(at: time)
                if expected != actual { found.append("\(index) expire \(time)") }
                probe = time
            case .reset:
                swift.reset()
                cxx.reset()
            }
            if swift.countdowns != cxx.countdowns { found.append("\(index) countdowns \(swift.countdowns) against \(cxx.countdowns)") }
            if swift.revision != cxx.revision { found.append("\(index) revision") }
            for time in [probe - 1, probe, probe + 30, probe + 400] {
                if swift.next(at: time) != cxx.next(at: time) { found.append("\(index) next at \(time)") }
                if swift.running(at: time) != cxx.running(at: time) { found.append("\(index) running at \(time)") }
            }
            if found.count > 10 { break }
        }
        return found
    }

    static func portal(_ seconds: Int, _ time: Double) -> Step { .read(CountdownRead(kind: .portal, seconds: seconds, sourceTime: time)) }
    static func drone(_ seconds: Int, _ time: Double) -> Step { .read(CountdownRead(kind: .drone, seconds: seconds, sourceTime: time)) }
    static func burnout(_ seconds: Int, _ time: Double) -> Step { .read(CountdownRead(kind: .burnout, seconds: seconds, sourceTime: time)) }

    @Test("The model's scenarios give the same readings and countdowns")
    func oracleScenarios() {
        let scenarios: [[Step]] = [
            [Self.portal(118, 100), Self.portal(118, 100.4), Self.portal(118, 100.6), Self.portal(119, 101), Self.portal(117, 101.5)],
            [Self.portal(91, 50), Self.portal(91, 50.05), Self.portal(91, 50.1), Self.portal(91, 53.5), Self.portal(91, 54)],
            [Self.portal(41, 309), Self.portal(41, 309.5), Self.portal(31, 320), Self.portal(31, 320.3),
             Self.portal(45, 309), Self.portal(45, 309.4), .expire(351), .expire(355)],
            (0..<10).flatMap { [Self.portal(200, Double($0 * 10)), Self.portal(200, Double($0 * 10) + 0.5)] },
            [Self.drone(3598, 10), Self.drone(3597, 11.2), Self.drone(3552, 57), Self.portal(60, 20), Self.portal(60, 20.5),
             Self.drone(3599, 400), Self.drone(3598, 401), .expire(401), .reset, Self.drone(3590, 402), Self.drone(3589, 403)],
            [Self.portal(301, 0), Self.portal(301, 0.5), Self.portal(0, 1), Self.portal(0, 1.5), Self.portal(-3, 2),
             Self.portal(5, .nan), Self.portal(5, 3), Self.portal(5, .infinity), .expire(.nan), .expire(.infinity)],
            [Self.burnout(12_545, 83.85), Self.burnout(12_545, 83.95), Self.burnout(12_545, 85), Self.burnout(12_444, 185),
             Self.burnout(12_444, 185.5), Self.portal(120, 12_500), Self.portal(120, 12_500.4), Self.burnout(9_000, 300),
             Self.burnout(9_000, 300.2), Self.drone(3598, 301), Self.drone(3597, 302), .expire(9_300), .expire(12_630)],
            [Self.burnout(14_401, 0), Self.burnout(14_401, 0.5), Self.burnout(0, 1), Self.burnout(0, 1.2), .reset,
             Self.burnout(60, 2), Self.portal(60, 2.1), Self.burnout(60, 2.3), Self.portal(60, 2.4)],
        ]
        for (index, steps) in scenarios.enumerated() {
            let found = Self.mismatches(steps)
            #expect(found.isEmpty, "scenario \(index): \(found)")
        }
    }

    @Test("Seeded random walks of reads, expiry and resets agree", arguments: 0..<20)
    func randomWalks(seed: Int) {
        var random = PaceRandom(seed: UInt64(seed) + 700)
        var time = 0.0
        var steps: [Step] = []
        var lastPortal = 120, lastDrone = 3600, lastBurnout = 12_000
        for _ in 0..<400 {
            time += [0.0, 0.05, 0.1, 0.2, 0.5, 1, 2.5, 4, 30][random.below(9)]
            switch random.below(11) {
            case 0...3:
                if random.below(3) > 0 { lastPortal = 1 + random.below(320) }
                steps.append(Self.portal(lastPortal, time))
            case 4:
                if random.below(3) > 0 { lastBurnout = random.below(14_500) }
                steps.append(Self.burnout(lastBurnout, time))
            case 5, 6:
                if random.below(4) == 0 { lastDrone = random.below(3602) }
                steps.append(Self.drone(lastDrone - Int(time.rounded()) % 5, time))
            case 7, 8:
                steps.append(.expire(time + Double(random.below(random.below(5) == 0 ? 15_000 : 200))))
            default:
                if random.below(8) == 0 { steps.append(.reset) }
            }
        }
        let found = Self.mismatches(steps)
        #expect(found.isEmpty, "\(found)")
    }
}
