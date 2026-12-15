import GlyphCoreCxx
import GlyphRecognition

/// `HackCountdownTracker` over the C++ core (glyph_logic_countdown.h).
public final class CxxHackCountdownTracker: HackCountdownTracking {
    private let handle: OpaquePointer

    public init() {
        guard let handle = gl_countdown_tracker_create() else { fatalError("gl_countdown_tracker_create: out of memory") }
        self.handle = handle
    }

    deinit { gl_countdown_tracker_destroy(handle) }

    public var countdowns: [HackCountdown] {
        var buffer = [gl_countdown](repeating: gl_countdown(), count: Int(GL_COUNTDOWN_CAPACITY))
        let count = Int(gl_countdown_tracker_countdowns(handle, &buffer))
        return buffer.prefix(count).map(Self.countdown)
    }

    public var revision: Int { Int(gl_countdown_tracker_revision(handle)) }

    public func accept(_ read: CountdownRead) -> CountdownReading? {
        var reading = gl_countdown_read()
        let raw = gl_countdown_read(kind: Self.kind(read.kind), seconds: Int32(clamping: read.seconds),
                                    sourceTime: read.sourceTime)
        guard gl_countdown_tracker_accept(handle, raw, &reading) else { return nil }
        return CountdownReading(kind: Self.kind(reading.kind), seconds: Int(reading.seconds),
                                sourceTime: reading.sourceTime)
    }

    @discardableResult
    public func expire(at time: Double) -> Bool { gl_countdown_tracker_expire(handle, time) }

    public func next(at time: Double) -> HackCountdown? {
        var countdown = gl_countdown()
        return gl_countdown_tracker_next(handle, time, &countdown) ? Self.countdown(countdown) : nil
    }

    public func running(at time: Double) -> Int { Int(gl_countdown_tracker_running(handle, time)) }

    public func reset() { gl_countdown_tracker_reset(handle) }

    private static func kind(_ kind: CountdownKind) -> gl_countdown_kind {
        switch kind {
        case .portal: return GL_COUNTDOWN_KIND_PORTAL
        case .drone: return GL_COUNTDOWN_KIND_DRONE
        case .burnout: return GL_COUNTDOWN_KIND_BURNOUT
        }
    }

    private static func kind(_ kind: gl_countdown_kind) -> CountdownKind {
        switch kind {
        case GL_COUNTDOWN_KIND_DRONE: return .drone
        case GL_COUNTDOWN_KIND_BURNOUT: return .burnout
        default: return .portal
        }
    }

    private static func countdown(_ countdown: gl_countdown) -> HackCountdown {
        HackCountdown(kind: kind(countdown.kind), endTime: countdown.endTime, sourceTime: countdown.sourceTime)
    }
}
