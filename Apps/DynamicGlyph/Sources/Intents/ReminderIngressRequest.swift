import Foundation

/// A long cooldown reminder's Open Ingress, from the alarm's button or a tap
/// on the notification, waiting until the app can act on it.
///
/// Kept, like the Control Center button's start (`ControlStartRequest`),
/// until the app is in front, which on a cold launch is after the request
/// arrived, and acted on at most once. Capturing, the game opens at once;
/// idle, the app asks for screen sharing first; anything under way is left
/// as it is. Pure, so every launch order can be tested.
struct ReminderIngressRequest: Equatable {
    /// What the app is doing when it looks at the request.
    struct AppState: Equatable {
        enum Capture: Equatable {
            case idle
            /// Waiting for screen sharing, or stopping a capture.
            case busy
            case capturing
        }

        /// In front and showing its screens, so a sheet can be presented and
        /// the game opened.
        var isActive: Bool
        /// First-run setup is on screen, which nothing may interrupt.
        var isSettingUp: Bool
        var capture: Capture
    }

    /// Why a request only brought the app forward.
    enum Skip: Equatable {
        case setup
        case busy
        /// Asked for too long ago to still be what the player wants.
        case expired
    }

    enum Outcome: Equatable {
        /// Nothing was asked for.
        case none
        /// Not in front yet: the request is kept.
        case wait
        /// Capture runs: switch to the game.
        case openIngress
        /// Ask for screen sharing as Home's Start does, and switch to the
        /// game once capture has started.
        case startThenOpenIngress
        /// The app is in front, and that is all.
        case skip(Skip)
    }

    /// The Control Center start's patience: neither a sheet nor the game
    /// appears long after the tap that asked for it.
    static let patience = ControlStartRequest.patience

    /// When the latest unanswered request arrived, in system uptime.
    private(set) var requestedAt: TimeInterval?

    var isPending: Bool { requestedAt != nil }

    /// Several taps before the app looks are one request.
    mutating func receive(at now: TimeInterval) {
        requestedAt = now
    }

    mutating func resolve(_ app: AppState, at now: TimeInterval) -> Outcome {
        guard let requestedAt else { return .none }
        if now - requestedAt > Self.patience {
            self.requestedAt = nil
            return .skip(.expired)
        }
        guard app.isActive else { return .wait }
        self.requestedAt = nil
        if app.isSettingUp { return .skip(.setup) }
        switch app.capture {
        case .capturing: return .openIngress
        case .busy: return .skip(.busy)
        case .idle: return .startThenOpenIngress
        }
    }
}
