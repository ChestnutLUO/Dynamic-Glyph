import Foundation
import GlyphRecognition

/// Show on the Island, a Dynamic Island setting: what the Island shows
/// during a hack while the floating window is open. Stored by raw value.
enum IslandDisplayMode: String, CaseIterable, Sendable {
    /// The default, and the Island as it always was: the hack's Glyphs, with
    /// the countdown beside them.
    case glyphsAndCountdown
    /// While the floating window is open the Island leaves a hack's Glyphs
    /// out and shows the countdown, or the waiting state, as between hacks.
    case countdownOnly

    static let standard = IslandDisplayMode.glyphsAndCountdown

    /// Whether the Island leaves the hack out. Only while the floating window
    /// is open, so the Glyphs are on screen in it: with the window turned
    /// off, closed, dismissed in the game or not yet started, the Island is
    /// where they are, and shows them in every mode.
    func hidesGlyphs(floatingWindowOpen: Bool) -> Bool {
        self == .countdownOnly && floatingWindowOpen
    }
}

/// Everything the Live Activity's content takes besides the snapshot, kept
/// by `GlyphActivityController` and applied to every frame it offers, so the
/// content is decided here and nowhere else.
struct ActivityContentOptions: Equatable {
    /// See `GlyphActivityContentState.animatesUpdates`.
    var animatesUpdates = false
    /// The next hack countdowns, as `CountdownDisplayPlan` last released them.
    var countdown: IslandCountdown?
    /// A long cooldown's question or answer, as `LongCooldownPrompt` last
    /// released it.
    var longCooldown: LongCooldownDisplay?
    var islandDisplayMode = IslandDisplayMode.standard
    /// The floating window is open: started, and not closed, failed or
    /// turned off (`CaptureEngine` derives it from the window's controller).
    var floatingWindowOpen = false

    var hidesGlyphs: Bool { islandDisplayMode.hidesGlyphs(floatingWindowOpen: floatingWindowOpen) }

    /// The content for `snapshot`. The hack stays in it for the Lock Screen;
    /// `islandCountdownOnly` tells the Island's presentations to leave it out
    /// (`GlyphActivityContentState.islandContent`).
    func content(_ snapshot: GlyphDisplaySnapshot, table: GlyphTable?,
                 atUptime now: Double) -> GlyphActivityContentState {
        var state = GlyphActivityContentState(snapshot, table: table, atUptime: now)
        state.animatesUpdates = animatesUpdates
        state.countdown = countdown
        state.longCooldown = longCooldown
        state.islandCountdownOnly = hidesGlyphs ? true : nil
        return state
    }
}
