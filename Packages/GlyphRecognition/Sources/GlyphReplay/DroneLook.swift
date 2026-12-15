import CoreGraphics
import Dispatch
import GlyphRecognitionCxx
import GlyphRecognitionImages

/// The capture's first step of a look at the drone view, on a replayed
/// frame: the planes' yellow, read from the frame drawn as BGRA planes, as
/// the app reads a BGRA capture.
enum DroneLook {
    /// Whether the planes may hold the footer's label
    /// (`RegionGate.footerMayHoldCandidate`), and the gate's own time in
    /// nanoseconds, the drawing left out. True when the frame cannot be
    /// drawn, as the app renders the label when its planes cannot be read.
    static func planesMayHoldLabel(_ image: CGImage) -> (passes: Bool, nanoseconds: UInt64) {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        return bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress,
                  let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else { return (true, 0) }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let planes = FramePlanes(format: .bgra, width: width, height: height, base: UnsafeRawPointer(base),
                                     bytesPerRow: width * 4)
            let started = DispatchTime.now().uptimeNanoseconds
            let passes = RegionGate.footerMayHoldCandidate(planes)
            return (passes, DispatchTime.now().uptimeNanoseconds - started)
        }
    }
}
