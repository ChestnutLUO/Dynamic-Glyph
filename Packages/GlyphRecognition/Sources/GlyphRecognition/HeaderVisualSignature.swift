import Foundation

/// Result of inspecting a header crop before Vision OCR (`headerVisualCache`).
///
/// Only `.empty` (virtually no lit pixels in the entire crop) skips Vision as
/// `.unknown`. An `.irregular` crop (bright objects like an edge tab, banner,
/// AssistiveTouch, or floating window beside or over text) **always** falls
/// through to Vision unchanged so a real readable header is never suppressed.
public enum HeaderVisualExtraction: Equatable, Sendable {
    /// Virtually no lit pixels (`max(R,G,B) >= presenceThreshold`) anywhere in
    /// the header crop: safe to skip Vision and report `.unknown`.
    case empty
    /// Lit pixels are present, but background or bounding geometry is irregular
    /// (e.g. edge tab, notification banner, AssistiveTouch, or PiP overlap):
    /// must run Vision directly without caching.
    case irregular
    /// Clean centered bright lettering on a dark background: eligible for
    /// two-frame confirmed template lookup and learning.
    case signature(HeaderVisualSignature)
}

/// A compact, resolution-independent visual fingerprint of a game header crop
/// (`GameUILayout.headerTextTop...headerTextBottom`).
///
/// Serves two zero-Vision fast paths behind the `headerVisualCache` cut:
/// 1. **Empty-crop gate**: returns `.empty` ONLY when the header crop holds
///    virtually no lit pixels (`< 0.3%` at `max(R,G,B) >= 95`), skipping Vision
///    in ~15 µs. Any crop with lit pixels whose geometry or background is
///    irregular returns `.irregular` and always proceeds to Vision.
/// 2. **Self-calibrating template matching**: represents clean centered bright
///    text as a 64×16 bitset (16 `UInt64` words) plus normalized geometry and
///    gold/white tint.
public struct HeaderVisualSignature: Equatable, Sendable {
    public static let maskWidth = 64
    public static let maskHeight = 16
    /// Low brightness threshold for the presence gate (catches dim fade-ins
    /// while rejecting dark backgrounds < 55).
    public static let presenceThreshold = 95
    /// Crisp stroke threshold for the 64×16 template bitset.
    public static let maskThreshold = 135

    /// Tight text bounding box width as a fraction of the crop width.
    public let widthFraction: Double
    /// Tight text bounding box height as a fraction of the full frame height.
    public let heightFraction: Double
    /// Horizontal center of the text bounding box as a fraction of crop width.
    public let centerFraction: Double
    /// True when the bright lettering has the warm gold tint of `GO!` / `开始`.
    public let isGold: Bool
    /// 16 rows of 64-bit masks (`maskWidth × maskHeight` = 1,024 bits).
    public let mask: [UInt64]
    /// Total number of set bits in `mask`.
    public let inkBits: Int

    public init(widthFraction: Double, heightFraction: Double, centerFraction: Double,
                isGold: Bool, mask: [UInt64], inkBits: Int) {
        self.widthFraction = widthFraction
        self.heightFraction = heightFraction
        self.centerFraction = centerFraction
        self.isGold = isGold
        self.mask = mask
        self.inkBits = inkBits
    }

    /// Inspects packed 24-bit RGB `pixels` (`width` pixels wide, `rows`
    /// relative to the start of `pixels`, from a frame of `frameHeight` rows).
    ///
    /// Returns `.empty` ONLY when virtually no lit pixels exist in the crop;
    /// `.irregular` when lit pixels exist but geometry/background is unsuitable
    /// for template caching (caller must still run Vision); or `.signature` for
    /// clean centered text eligible for template lookup/learning.
    public static func inspect(rgb pixels: [UInt8], width: Int, rows: Range<Int>,
                               frameHeight: Int) -> HeaderVisualExtraction {
        guard width > 0, frameHeight > 0, !rows.isEmpty, rows.lowerBound >= 0,
              pixels.count >= rows.upperBound * width * 3 else { return .irregular }
        return pixels.withUnsafeBufferPointer { buffer in
            inspect(rgb: buffer.baseAddress!, width: width, stride: width * 3,
                    bytesPerPixel: 3, redOffset: 0, greenOffset: 1, blueOffset: 2,
                    rowStart: rows.lowerBound, rowCount: rows.count, frameHeight: frameHeight)
        }
    }

    /// Convenience returning the clean signature when `.signature`, else `nil`.
    public static func extract(rgb pixels: [UInt8], width: Int, rows: Range<Int>,
                               frameHeight: Int) -> HeaderVisualSignature? {
        if case .signature(let sig) = inspect(rgb: pixels, width: width, rows: rows, frameHeight: frameHeight) {
            return sig
        }
        return nil
    }

    /// Low-level inspection from an arbitrary RGB/RGBA/BGRA pixel buffer.
    public static func inspect(rgb base: UnsafePointer<UInt8>, width: Int, stride: Int,
                               bytesPerPixel: Int, redOffset: Int, greenOffset: Int, blueOffset: Int,
                               rowStart: Int, rowCount: Int, frameHeight: Int) -> HeaderVisualExtraction {
        guard width > 0, rowCount > 0, frameHeight > 0,
              bytesPerPixel >= 3, stride >= width * bytesPerPixel else { return .irregular }

        let total = width * rowCount
        var darkCount = 0
        var presentCount = 0
        var peak = 0
        var sumR = 0, sumG = 0, sumB = 0
        var rowPresent = [Int](repeating: 0, count: rowCount)
        var colPresent = [Int](repeating: 0, count: width)

        let margin = width / 50
        let scanLeft = margin
        let scanRight = width - margin
        guard scanRight > scanLeft else { return .irregular }

        for y in 0..<rowCount {
            let rowPtr = base + (rowStart + y) * stride
            var rPresent = 0
            for x in 0..<width {
                let p = rowPtr + x * bytesPerPixel
                let r = Int(p[redOffset])
                let g = Int(p[greenOffset])
                let b = Int(p[blueOffset])
                let luma = (77 * r + 150 * g + 29 * b) >> 8
                if luma < 55 { darkCount += 1 }
                let hi = max(r, max(g, b))
                if hi > peak { peak = hi }
                if hi >= Self.presenceThreshold {
                    presentCount += 1
                    if x >= scanLeft && x < scanRight {
                        rPresent += 1
                        colPresent[x] += 1
                        sumR += r; sumG += g; sumB += b
                    }
                }
            }
            rowPresent[y] = rPresent
        }

        // Empty-crop gate: ONLY reject when the entire crop has virtually no
        // lit pixels (`< 0.3%` at >= 95). Any bright object (edge tab, banner,
        // AssistiveTouch, floating window) passes this gate and will reach
        // Vision if its geometry is irregular.
        let minPresent = max(30, Int(Double(total) * 0.003))
        guard presentCount >= minPresent else { return .empty }

        // From here on, failing a geometry or background check returns
        // `.irregular` (run Vision, do not cache) — NEVER `.empty`.
        let darkFraction = Double(darkCount) / Double(total)
        guard darkFraction >= 0.35 else { return .irregular }

        // Tight bounding box of text pixels (ignoring 1-px noise).
        var minY = rowCount, maxY = -1
        for y in 0..<rowCount where rowPresent[y] >= 2 {
            if y < minY { minY = y }
            maxY = y
        }
        var minX = width, maxX = -1
        for x in scanLeft..<scanRight where colPresent[x] >= 2 {
            if x < minX { minX = x }
            maxX = x
        }
        guard maxX >= minX, maxY >= minY else { return .irregular }

        let boxW = maxX - minX + 1
        let boxH = maxY - minY + 1
        let widthFraction = Double(boxW) / Double(width)
        let heightFraction = Double(boxH) / Double(frameHeight)
        let centerFraction = Double(minX + maxX) * 0.5 / Double(width)

        guard boxH >= max(10, Int(Double(frameHeight) * 0.012)) else { return .irregular }
        guard widthFraction <= 0.96 else { return .irregular }
        guard abs(centerFraction - 0.5) <= 0.20 else { return .irregular }

        let avgR = Double(sumR) / Double(presentCount)
        let avgG = Double(sumG) / Double(presentCount)
        let avgB = Double(sumB) / Double(presentCount)
        let isGold = (avgR - avgB >= 40.0) && (avgG - avgB >= 20.0)

        // Adaptive crisp threshold for the 64×16 stroke bitset (135 at full
        // brightness, scaling down to 95 for any dim fade-in frame).
        let bitThreshold = min(Self.maskThreshold, max(Self.presenceThreshold, (peak * 3) / 5))
        var mask = [UInt64](repeating: 0, count: Self.maskHeight)
        var inkBits = 0
        for gy in 0..<Self.maskHeight {
            let sy = minY + (gy * boxH) / Self.maskHeight
            let rowPtr = base + (rowStart + sy) * stride
            var word: UInt64 = 0
            for gx in 0..<Self.maskWidth {
                let sx = minX + (gx * boxW) / Self.maskWidth
                let p = rowPtr + sx * bytesPerPixel
                let hi = max(Int(p[redOffset]), max(Int(p[greenOffset]), Int(p[blueOffset])))
                if hi >= bitThreshold {
                    word |= (UInt64(1) << UInt64(gx))
                }
            }
            mask[gy] = word
            inkBits += word.nonzeroBitCount
        }
        guard inkBits >= 16 else { return .irregular }
        return .signature(HeaderVisualSignature(widthFraction: widthFraction, heightFraction: heightFraction,
                                                centerFraction: centerFraction, isGold: isGold,
                                                mask: mask, inkBits: inkBits))
    }

    /// Intersection-over-Union of the 64×16 bright text masks, in `0...1`.
    public func iou(with other: HeaderVisualSignature) -> Double {
        guard mask.count == Self.maskHeight, other.mask.count == Self.maskHeight else { return 0 }
        var inter = 0
        var uni = 0
        for i in 0..<Self.maskHeight {
            inter += (mask[i] & other.mask[i]).nonzeroBitCount
            uni += (mask[i] | other.mask[i]).nonzeroBitCount
        }
        return uni > 0 ? Double(inter) / Double(uni) : 0
    }

    /// True when two signatures represent the same rendered phrase.
    public func matches(_ other: HeaderVisualSignature, minimumIoU: Double = 0.78) -> Bool {
        guard isGold == other.isGold,
              abs(widthFraction - other.widthFraction) <= 0.025,
              abs(heightFraction - other.heightFraction) <= 0.010,
              abs(centerFraction - other.centerFraction) <= 0.03 else { return false }
        return iou(with: other) >= minimumIoU
    }
}

/// Thread-safe, self-calibrating template cache for zero-Vision header
/// recognition (`headerVisualCache` cut).
///
/// Safety guarantees:
/// - **Two-frame confirmation**: a visual signature is promoted to an active
///   template only after two distinct frames (`sourceTime` differs) produce
///   agreeing Vision readings (`phase` and `matchedText`). A single-frame OCR
///   glitch can never poison the session.
/// - **Periodic spot-checks**: every `spotCheckEveryHits` hits or
///   `spotCheckInterval` seconds, one real Vision read is allowed through to
///   re-verify the template; any disagreement immediately evicts it.
/// - **Conflict refusal**: if two confirmed templates with different phases
///   match the same frame, lookup returns `nil` and falls back to Vision.
public final class HeaderTemplateCache: @unchecked Sendable {
    private struct PendingEntry {
        let language: GameLanguage
        let signature: HeaderVisualSignature
        let reading: HeaderReading
        let firstSourceTime: Double
    }

    private struct ConfirmedEntry {
        let language: GameLanguage
        let signature: HeaderVisualSignature
        let reading: HeaderReading
        var hitsSinceVerify: Int
        var lastVerifiedAt: Double
    }

    private let lock = NSLock()
    private var pending: [PendingEntry] = []
    private var confirmed: [ConfirmedEntry] = []
    private let maxEntriesPerLanguage: Int
    public let spotCheckEveryHits: Int
    public let spotCheckInterval: Double

    public private(set) var hits = 0
    public private(set) var misses = 0
    public private(set) var gateSkips = 0
    public private(set) var spotChecks = 0
    public private(set) var evictions = 0

    public init(maxEntriesPerLanguage: Int = 32, spotCheckEveryHits: Int = 25,
                spotCheckInterval: Double = 30.0) {
        self.maxEntriesPerLanguage = max(8, maxEntriesPerLanguage)
        self.spotCheckEveryHits = max(1, spotCheckEveryHits)
        self.spotCheckInterval = max(1.0, spotCheckInterval)
    }

    /// Looks up `signature` for `language` among confirmed templates only.
    /// Returns a reading stamped at `sourceTime` on an unambiguous high-IoU
    /// hit, or `nil` when uncached, conflicting, or due for a periodic Vision
    /// spot-check.
    public func lookup(_ signature: HeaderVisualSignature, language: GameLanguage,
                       sourceTime: Double) -> HeaderReading? {
        lock.lock()
        defer { lock.unlock() }
        var bestIndex: Int?
        var bestScore = 0.0
        var conflict = false
        for (index, entry) in confirmed.enumerated() where entry.language == language {
            let threshold = entry.reading.phase == .unknown ? 0.85 : 0.78
            guard signature.matches(entry.signature, minimumIoU: threshold) else { continue }
            let score = signature.iou(with: entry.signature)
            if let existing = bestIndex, confirmed[existing].reading.phase != entry.reading.phase {
                conflict = true
                break
            }
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        guard !conflict, let index = bestIndex else {
            misses += 1
            return nil
        }
        let age = abs(sourceTime - confirmed[index].lastVerifiedAt)
        if confirmed[index].hitsSinceVerify >= spotCheckEveryHits || age >= spotCheckInterval {
            spotChecks += 1
            return nil
        }
        confirmed[index].hitsSinceVerify += 1
        hits += 1
        return confirmed[index].reading.at(sourceTime: sourceTime)
    }

    /// Records a presence-gate skip (no header text in crop) for metrics.
    public func recordGateSkip() {
        lock.lock()
        gateSkips += 1
        lock.unlock()
    }

    /// Feeds a real Vision reading into the two-frame confirmation pipeline
    /// and updates or evicts any matching confirmed template.
    public func learn(_ signature: HeaderVisualSignature, reading: HeaderReading, language: GameLanguage) {
        lock.lock()
        defer { lock.unlock() }

        // 1. Check against confirmed entries first (spot-check / conflict check).
        var conflictedConfirmed = false
        var verifiedExisting = false
        var index = confirmed.count - 1
        while index >= 0 {
            let entry = confirmed[index]
            if entry.language == language && signature.matches(entry.signature, minimumIoU: 0.72) {
                if Self.readingsAgree(entry.reading, reading) {
                    confirmed[index].hitsSinceVerify = 0
                    confirmed[index].lastVerifiedAt = reading.sourceTime
                    verifiedExisting = true
                } else {
                    confirmed.remove(at: index)
                    evictions += 1
                    conflictedConfirmed = true
                }
            }
            index -= 1
        }
        if conflictedConfirmed {
            pending.removeAll { $0.language == language && signature.matches($0.signature, minimumIoU: 0.72) }
            return
        }
        if verifiedExisting { return }

        // 2. Check against pending entries: promote only on a second distinct
        //    frame that agrees on phase and matched text.
        let matchThreshold = reading.phase == .unknown ? 0.85 : 0.78
        if let pendingIdx = pending.firstIndex(where: {
            $0.language == language && signature.matches($0.signature, minimumIoU: matchThreshold)
        }) {
            let candidate = pending[pendingIdx]
            if !Self.readingsAgree(candidate.reading, reading) {
                pending.remove(at: pendingIdx)
                return
            }
            guard reading.sourceTime != candidate.firstSourceTime else { return }
            pending.remove(at: pendingIdx)
            insertConfirmed(ConfirmedEntry(language: language, signature: signature, reading: reading,
                                           hitsSinceVerify: 0, lastVerifiedAt: reading.sourceTime))
            return
        }

        // 3. Record first observation as pending (bounded per language).
        let langPending = pending.filter { $0.language == language }.count
        if langPending >= maxEntriesPerLanguage,
           let oldest = pending.firstIndex(where: { $0.language == language }) {
            pending.remove(at: oldest)
        }
        pending.append(PendingEntry(language: language, signature: signature, reading: reading,
                                    firstSourceTime: reading.sourceTime))
    }

    private func insertConfirmed(_ entry: ConfirmedEntry) {
        let langCount = confirmed.filter { $0.language == entry.language }.count
        if langCount >= maxEntriesPerLanguage {
            if let idx = confirmed.firstIndex(where: { $0.language == entry.language && $0.reading.phase == .unknown }) {
                confirmed.remove(at: idx)
            } else if let idx = confirmed.firstIndex(where: { $0.language == entry.language }) {
                confirmed.remove(at: idx)
            }
        }
        confirmed.append(entry)
    }

    private static func readingsAgree(_ a: HeaderReading, _ b: HeaderReading) -> Bool {
        a.phase == b.phase && a.matchedText == b.matchedText
    }

    public func reset() {
        lock.lock()
        pending.removeAll()
        confirmed.removeAll()
        hits = 0; misses = 0; gateSkips = 0; spotChecks = 0; evictions = 0
        lock.unlock()
    }
}
