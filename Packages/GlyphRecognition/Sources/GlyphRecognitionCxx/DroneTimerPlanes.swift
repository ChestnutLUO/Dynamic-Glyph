import GlyphCoreCxx
import GlyphRecognitionImages

/// `DroneTimerProbe.pinkCells` straight from the capture's planes, so a look
/// at the drone view renders nothing: BGRA is read in place, and NV12 has the
/// box's rows alone converted to RGB, BT.709, as the C++ colour readers
/// convert a capture. Both engine arms use it, beside the engine, as they
/// use `RegionGate`.
public enum DroneTimerPlanes {
    /// The timer box's pink cells, or nil when the planes or the box cannot
    /// be read.
    public static func pinkCells(_ planes: FramePlanes) -> UInt64? {
        let rect = DroneTimerProbe.textRect(width: planes.width, height: planes.height)
        guard let left = Int(exactly: rect.minX), let top = Int(exactly: rect.minY),
              let width = Int(exactly: rect.width), let height = Int(exactly: rect.height),
              left >= 0, top >= 0, width > 0, height > 0,
              left + width <= planes.width, top + height <= planes.height else { return nil }
        switch planes.format {
        case .bgra:
            guard planes.bytesPerRow >= planes.width * 4 else { return nil }
            let base = planes.base.assumingMemoryBound(to: UInt8.self)
            return DroneTimerProbe.pinkCells(width: width, height: height) { x, y in
                let pixel = base + (top + y) * planes.bytesPerRow + (left + x) * 4
                return (pixel[2], pixel[1], pixel[0])
            }
        case .nv12(let videoRange):
            // A chroma pair serves two columns, so the conversion starts on
            // an even one.
            let even = left & ~1, shift = left - even, span = width + shift
            guard let chroma = planes.chroma, planes.bytesPerRow >= even + span,
                  planes.chromaBytesPerRow >= even + (span + 1) / 2 * 2,
                  let lumaStride = Int32(exactly: planes.bytesPerRow),
                  let chromaStride = Int32(exactly: planes.chromaBytesPerRow),
                  let spanWidth = Int32(exactly: span), let frameHeight = Int32(exactly: planes.height),
                  let rowTop = Int32(exactly: top), let rowCount = Int32(exactly: height) else { return nil }
            var rgb = [UInt8](repeating: 0, count: span * height * 3)
            rgb.withUnsafeMutableBufferPointer { out in
                gc_rgb_from_nv12(planes.base.assumingMemoryBound(to: UInt8.self) + even, lumaStride,
                                 chroma.assumingMemoryBound(to: UInt8.self) + even, chromaStride,
                                 spanWidth, frameHeight, rowTop, rowCount, videoRange, out.baseAddress)
            }
            return DroneTimerProbe.pinkCells(width: width, height: height) { x, y in
                let index = (y * span + x + shift) * 3
                return (rgb[index], rgb[index + 1], rgb[index + 2])
            }
        }
    }
}
