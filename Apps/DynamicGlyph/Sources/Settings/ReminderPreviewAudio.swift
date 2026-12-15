import AVFoundation

/// How the sound preview uses the app's audio session. A preview is a sound
/// the player asked to hear, and an alarm rings in Silent mode, so it plays
/// in `.playback`, which ignores the Silent switch, ducking other audio
/// while it plays. The session is claimed only for the preview and handed
/// back as `.ambient`, the category that interrupts no one.
enum ReminderPreviewAudio {
    /// A session already playing over other audio, the floating window's
    /// while capture runs, ignores the Silent switch: the preview plays in it
    /// as it is.
    static func claimsSession(category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions) -> Bool {
        !(category == .playback && options.contains(.mixWithOthers))
    }

    /// Whether the preview's session is still the preview's to release: the
    /// floating window, opened meanwhile, sets its own mode and keeps it.
    static func releasesSession(category: AVAudioSession.Category, mode: AVAudioSession.Mode) -> Bool {
        category == .playback && mode == .default
    }
}
