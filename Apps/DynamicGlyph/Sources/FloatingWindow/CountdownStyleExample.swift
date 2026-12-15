import CoreGraphics
import GlyphRecognition
import GlyphRecognitionImages

/// The example of a floating window style that Settings shows: the window
/// between hacks with a portal's countdown and two more, drawn by the
/// renderer the window uses, at one moment. A picture, not a live preview:
/// no timer, no animation.
enum CountdownStyleExample {
    static let countdown = WindowCountdown(portalSeconds: [118, 185, 260], droneSeconds: nil)

    static func snapshot() -> GlyphDisplaySnapshot {
        .waiting(sessionID: CaptureSessionID(rawValue: 0), liveness: .live, acceptance: .trackingSequence)
    }

    static func picture(_ style: FloatingCountdownStyle, canvas: PiPCanvasConfiguration,
                        uptime: Double) -> CGImage? {
        GlyphDisplayRenderer(table: nil).image(snapshot(), canvas: canvas, atUptime: uptime, windowWidth: nil,
                                               countdown: countdown, countdownStyle: style)
    }
}
