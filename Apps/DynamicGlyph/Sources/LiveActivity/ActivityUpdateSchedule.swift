import GlyphRecognition

/// What an alerting Live Activity update is for. Each kind waits apart from
/// the other, so a short cooldown's reminder and a long cooldown's question
/// never overwrite each other's alert or text.
enum ActivityAlert: Equatable {
    /// The next hack reminder, this many seconds before the portal's
    /// cooldown ends.
    case shortCooldown(secondsBefore: Int)
    /// A long cooldown's question, as it first shows.
    case longCooldownQuestion(kind: CountdownKind)

    var isShortCooldown: Bool {
        if case .shortCooldown = self { return true }
        return false
    }
}

/// Coalesces activity content using an injected monotonic clock. Freshness is
/// renewed only by an incoming observation, never by replaying a timer's cache.
struct ActivityUpdateSchedule<Content> {
    /// How often the Island may change. Faster while the player is drawing,
    /// when the Glyph to draw next is the whole point of the display; slower
    /// otherwise, because every update costs battery and system budget.
    struct Pace: Equatable {
        let minimumInterval: Double
        let refreshInterval: Double

        static var standard: Pace { Pace(minimumInterval: 0.4, refreshInterval: 1) }
        // A fresh change still gets the 0.15 s path. Re-sending unchanged
        // guidance twice a second repeatedly animates the tiny Island glyph;
        // renew well before its three-second stale deadline instead.
        static var input: Pace { Pace(minimumInterval: 0.15, refreshInterval: 1.5) }
        /// Between gear drops nothing changes but the claim that capture runs.
        static var watching: Pace { Pace(minimumInterval: 0.4, refreshInterval: 10) }
    }

    struct Update {
        let content: Content
        let key: String
        /// Expiry of the underlying observation, in host uptime. A delayed
        /// flush must not grant an old observation another freshness interval.
        let freshUntil: Double?
        let pace: Pace
        /// The alert it is sent with.
        var alert: ActivityAlert?
    }

    /// Clock jitter allowance, as in the recorder's frame gate: without it a
    /// renewal due at exactly the interval slips to the next observation.
    private static var tolerance: Double { 0.002 }

    private(set) var pending: Update?
    /// An update has been handed to the system and not yet acknowledged.
    /// Only one is ever outstanding: two in flight can finish out of order and
    /// leave the older one on screen.
    private(set) var isSending = false
    private var lastKey: String?
    private var lastSent = -Double.infinity
    /// Alerts offered that have not gone out yet, at most one of each kind,
    /// the short cooldown's first. One update carries one alert, so a second
    /// goes out with the update after.
    private(set) var alertsWaiting: [ActivityAlert] = []

    mutating func didSend(key: String, at now: Double) {
        lastKey = key
        lastSent = now
        pending = nil
    }

    /// Returns the delay until a pending update may be sent, or nil when no
    /// update is needed. Every offer supersedes the previous pending value,
    /// including an A → B → A transition back to the already displayed state.
    ///
    /// An offer with an `alert` must go out on time: it is due at once,
    /// whatever the pace; the offers after it carry it until it is sent, so a
    /// newer frame cannot drop it; and it is sent even when nothing it shows
    /// changed, or the observation has expired (the Island then draws it as
    /// paused). It waits only while an earlier update is still with the
    /// system, so the two cannot land out of order. A newer alert of the same
    /// kind replaces a waiting one; one of the other kind waits beside it.
    mutating func offer(_ content: Content, key: String, freshUntil: Double?, at now: Double,
                        pace: Pace = .standard, alert: ActivityAlert? = nil) -> Double? {
        if let alert {
            alertsWaiting.removeAll { $0.isShortCooldown == alert.isShortCooldown }
            alertsWaiting.append(alert)
            alertsWaiting.sort { $0.isShortCooldown && !$1.isShortCooldown }
        }
        pending = nil
        if alertsWaiting.isEmpty {
            if let freshUntil, freshUntil <= now { return nil }
            if key == lastKey {
                guard freshUntil != nil, now - lastSent >= pace.refreshInterval - Self.tolerance else { return nil }
            }
        }
        pending = Update(content: content, key: key, freshUntil: freshUntil, pace: pace, alert: alertsWaiting.first)
        return delayUntilDue(at: now)
    }

    /// Seconds until the pending update may be sent; nil when there is none.
    func delayUntilDue(at now: Double) -> Double? {
        guard let pending else { return nil }
        if pending.alert != nil { return 0 }
        let delay = lastSent + pending.pace.minimumInterval - now
        return delay > Self.tolerance ? delay : 0
    }

    /// The update to send now, if one is due and none is still outstanding.
    /// A refused take keeps the pending update for the next attempt. When
    /// another alert still waits, the same content stays pending with it,
    /// due as soon as this one is acknowledged.
    mutating func take(at now: Double) -> Update? {
        guard !isSending, let update = pending else { return nil }
        if update.alert == nil {
            guard now >= lastSent + update.pace.minimumInterval - Self.tolerance else { return nil }
            pending = nil
            if let expiry = update.freshUntil, expiry <= now { return nil }
        }
        didSend(key: update.key, at: now)
        if let alert = update.alert {
            alertsWaiting.removeAll { $0 == alert }
            if let next = alertsWaiting.first {
                pending = Update(content: update.content, key: update.key, freshUntil: update.freshUntil,
                                 pace: update.pace, alert: next)
            }
        }
        isSending = true
        return update
    }

    /// The system has taken the last update.
    mutating func sendFinished() {
        isSending = false
    }
}
