import AVFoundation
import Foundation
import GlyphRecognition

/// Feeds the Picture in Picture layer from a background queue.
///
/// iOS 27 deprecates `AVSampleBufferVideoRenderer`'s direct enqueue path in
/// favour of a receiver obtained from an `AVSampleBufferRenderSynchronizer`.
/// The deprecated calls below are deliberate and the warnings are left visible.
/// The new path changes the timing model from "display immediately" to a
/// synchronizer timeline, and its interaction with
/// `AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer:)` is
/// untested here; this path is the one Spike A demonstrated keeping a session
/// alive on device. Migrating it is follow-up work with its own device test,
/// not something to slip in underneath the display this milestone is about.
///
/// Two separate rates, on purpose. Frames are enqueued at a steady 15 Hz
/// because that is the cadence Spike A kept a session alive with, and nothing
/// yet shows that event-only enqueueing survives backgrounding on this OS.
/// Pixels are only redrawn when the model actually changed, so a held
/// presentation costs one draw and then repeats. A next hack countdown adds
/// one redraw a second while it is drawn, which is while the window can be
/// seen.
final class GlyphPiPRenderLoop {
    struct Stats: Sendable {
        var ticks: UInt64 = 0
        var enqueued: UInt64 = 0
        var redraws: UInt64 = 0
        var notReady: UInt64 = 0
        var rendererFailures: UInt64 = 0
        var poolExhausted: UInt64 = 0
        var lastEnqueueUptime: Double = 0
    }

    /// Called on the main queue for anything worth putting in the event log.
    var onEvent: ((String) -> Void)?

    /// Everything drawn into a cached PiP frame, compared by value so 15 Hz
    /// keepalive ticks avoid allocating strings or looking up localized copy.
    private struct RenderKey: Equatable {
        let captureSessionID: CaptureSessionID
        let hackID: Int
        let revision: Int
        let currentSlotIndex: Int?
        let inputSlotIndex: Int?
        let provisionalGlyph: GlyphID?
        let indicatorsObstructed: Bool
        let displayStatus: DisplayStatus
        let state: TrackingState
        let phaseSource: PhaseSource
        let acceptance: AcceptanceMode
        let windowWidth: Double?
        let inputCheckKey: String
        let visibleGear: GearDropDisplay?
        let hackOver: Bool
        let tint: ReadingModeTint
        let notice: String?
        let countdown: WindowCountdown?
        let countdownStyle: FloatingCountdownStyle
    }

    private let lock = NSLock()
    private var stats = Stats()
    private var pending: GlyphDisplaySnapshot
    private var drawnKey: RenderKey?
    private var drawnBuffer: CVPixelBuffer?

    private let layer: AVSampleBufferDisplayLayer
    private var factory: GlyphFrameFactory
    private let table: GlyphTable?
    private var pendingCanvas: PiPCanvasConfiguration
    private var windowWidth: Double?
    /// The running next hack countdowns, nearest first, and whether anyone
    /// can see the window: open over the game, or inline in the app.
    private var countdowns: [PlacedCountdown] = []
    private var droneOnHourScale = true
    private var countdownsVisible = false
    /// When portal countdowns ran out, for the colour style's ready flash.
    private var endedPortals = EndedPortals()
    private var countdownStyle: FloatingCountdownStyle = .standard
    /// A line in place of the waiting line between hacks, such as a long
    /// cooldown's "Alarm set for 14:32".
    private var notice: String?
    /// The Diagnostics debug fill, read once a tick; nil draws as always.
    private let readingMode: ReadingModeSignal?
    private let queue = DispatchQueue(label: "spikeB.pip.render", qos: .userInitiated,
                                      autoreleaseFrequency: .workItem)
    private var timer: DispatchSourceTimer?

    init(layer: AVSampleBufferDisplayLayer, table: GlyphTable?, initial: GlyphDisplaySnapshot,
         canvas: PiPCanvasConfiguration = .standard, readingMode: ReadingModeSignal? = nil) {
        self.layer = layer
        self.readingMode = readingMode
        self.table = table
        self.factory = GlyphFrameFactory(table: table, canvas: canvas, accent: Self.themeAccent)
        self.pendingCanvas = canvas
        self.pending = initial
    }

    func update(_ snapshot: GlyphDisplaySnapshot) {
        lock.lock()
        pending = snapshot
        lock.unlock()
    }

    func updateCanvas(_ canvas: PiPCanvasConfiguration) {
        lock.lock()
        pendingCanvas = canvas
        lock.unlock()
    }

    func updateCountdowns(_ countdowns: [PlacedCountdown], droneOnHourScale: Bool) {
        let now = Date()
        lock.lock()
        endedPortals.update(from: self.countdowns, to: countdowns, at: now)
        self.countdowns = countdowns
        self.droneOnHourScale = droneOnHourScale
        lock.unlock()
    }

    func updateCountdownStyle(_ style: FloatingCountdownStyle) {
        lock.lock()
        countdownStyle = style
        lock.unlock()
    }

    func updateNotice(_ notice: String?) {
        lock.lock()
        self.notice = notice
        lock.unlock()
    }

    func setCountdownsVisible(_ visible: Bool) {
        lock.lock()
        countdownsVisible = visible
        lock.unlock()
    }

    /// The floating window's width in points, as iOS reports it.
    func updateWindowWidth(_ width: Double) {
        lock.lock()
        windowWidth = width
        lock.unlock()
    }

    func snapshotStats() -> Stats {
        lock.lock()
        defer { lock.unlock() }
        return stats
    }

    func start() {
        // A DispatchSourceTimer rather than CADisplayLink: the latter stops in
        // the background, which is when this display matters most.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / 15.0, leeway: .milliseconds(12))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.drawnBuffer = nil
            self.drawnKey = nil
            self.lock.unlock()
            self.layer.sampleBufferRenderer.flush()
        }
    }

    private func tick() {
        // The Power section's floating-window time: every tick, and the
        // redraws within them.
        let meter = PowerMeter.shared
        let tickStarted = meter.now()
        defer { meter.finish(.pipTick, since: tickStarted) }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let snapshot = pending
        let canvas = pendingCanvas
        let windowWidth = windowWidth
        let date = Date()
        endedPortals.forget(at: date)
        let countdowns = countdownsVisible ? countdowns : []
        let ended = countdownsVisible ? endedPortals.ends : []
        let style = countdownStyle
        let droneOnHourScale = droneOnHourScale
        let notice = notice
        var previousKey = drawnKey
        var buffer = drawnBuffer
        lock.unlock()
        // Changes only when the gate's pace or the switch does, so a steady
        // state still costs one draw.
        let tint = readingMode?.displayed ?? .none

        // Pool, format description and cached pixels change together on the
        // render queue. Never wrap an old-size buffer in the new format.
        if factory.canvas != canvas {
            factory = GlyphFrameFactory(table: table, canvas: canvas, accent: Self.themeAccent)
            layer.sampleBufferRenderer.flush()
            buffer = nil
            previousKey = nil
            lock.lock()
            drawnBuffer = nil
            drawnKey = nil
            lock.unlock()
            report("canvas applied: \(canvas.width)x\(canvas.height) at \(canvas.resolution)x")
        }

        // Everything the frame actually shows has to be in this key. Keying on
        // `revision` alone left the highlight and the visible shape stale for
        // the whole of the input phase, because the indicator advancing is a
        // reading rather than a tracking decision. Key on `displayStatus`
        // (plus `state`, `phaseSource`, `acceptance`, and `visibleGear`, which
        // together determine `statusLine(atUptime:)`) rather than calling
        // `statusLine` or formatting strings on every 15 Hz tick.
        let countdown = WindowCountdown(countdowns, endedPortals: ended, droneOnHourScale: droneOnHourScale, at: date)
        let key = RenderKey(
            captureSessionID: snapshot.captureSessionID,
            hackID: snapshot.hackID,
            revision: snapshot.revision,
            currentSlotIndex: snapshot.currentSlotIndex,
            inputSlotIndex: snapshot.inputSlotIndex,
            provisionalGlyph: snapshot.provisionalGlyph,
            indicatorsObstructed: snapshot.indicatorsObstructed,
            displayStatus: snapshot.displayStatus(atUptime: now),
            state: snapshot.state,
            phaseSource: snapshot.phaseSource,
            acceptance: snapshot.acceptance,
            windowWidth: windowWidth,
            inputCheckKey: snapshot.inputChecks.isEmpty ? "" : snapshot.inputCheckRenderKey(atUptime: now),
            visibleGear: snapshot.visibleGear(atUptime: now),
            hackOver: snapshot.hackOver,
            tint: tint,
            notice: notice,
            countdown: countdown,
            countdownStyle: style)
        if key != previousKey || buffer == nil {
            let drawStarted = meter.now()
            let made = factory.makePixelBuffer(snapshot, atUptime: now, windowWidth: windowWidth, tint: tint,
                                               countdown: countdown, style: style, notice: notice)
            meter.finish(.pipDraw, since: drawStarted)
            guard let drawn = made else {
                lock.lock(); stats.poolExhausted &+= 1; stats.ticks &+= 1; lock.unlock()
                return
            }
            buffer = drawn
            lock.lock()
            drawnBuffer = drawn
            drawnKey = key
            stats.redraws &+= 1
            lock.unlock()
        }

        lock.lock(); stats.ticks &+= 1; lock.unlock()
        guard let buffer, let sample = factory.makeSampleBuffer(from: buffer) else { return }

        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed {
            lock.lock(); stats.rendererFailures &+= 1; lock.unlock()
            report("PiP renderer failed: \(renderer.error?.localizedDescription ?? "unknown") — flushing")
            renderer.flush()
            return
        }
        guard renderer.isReadyForMoreMediaData else {
            lock.lock(); stats.notReady &+= 1; lock.unlock()
            return
        }
        renderer.enqueue(sample)
        lock.lock()
        stats.enqueued &+= 1
        stats.lastEnqueueUptime = now
        lock.unlock()
    }

    private func report(_ message: String) {
        guard let onEvent else { return }
        DispatchQueue.main.async { onEvent(message) }
    }

    /// The chosen theme's Glyph accent, read when the window starts
    /// or its canvas changes; nil, for every theme that keeps the default
    /// lavender, leaves the palette as is.
    private static var themeAccent: CGColor? {
        let theme = AppearancePreferences().theme
        return theme.changesGlyphAccent ? theme.glyphAccentCGColor : nil
    }
}
