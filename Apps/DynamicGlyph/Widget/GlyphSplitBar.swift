import SwiftUI
import GlyphRecognition

/// Several countdowns on one bar of a fixed scale, one band per countdown,
/// each band ending where its countdown ends, all drained by the system
/// between the app's updates.
///
/// Each band is a system `ProgressView(timerInterval:countsDown:)` used as a
/// mask. The system bar's track can be neither styled nor hidden (Developer
/// Forums thread 834337, item 2), and stacked bars would stack their tracks,
/// so the bar is drawn white over black, pushed to black and white by
/// contrast, and turned into alpha: the time left paints the band's colour,
/// the track vanishes. One static track is drawn under all the bands.
///
/// Bands are laid from the furthest, at the back, to the nearest, on top.
/// Under each band but the furthest lies a cut in `cutColour` that ends
/// `cutSeconds` after it: every layer drains at the same pace, so the cut
/// keeps its width and moves with the band's end without an update.
struct GlyphSplitBar: View {
    struct Band: Hashable {
        let end: Date
        let colour: Color
    }

    /// Nearest first.
    let bands: [Band]
    /// The bar's full length in seconds: a band is full until this long
    /// before its end. The floating window's five minutes by default.
    var scale: TimeInterval = TimeInterval(CountdownScale.seconds)
    var thickness: CGFloat = 12
    /// 2.5 points of a 356-point bar on the five minute scale.
    var cutSeconds: TimeInterval = 2.1
    var cutColour: Color = .black
    var trackColour: Color = Color.white.opacity(0.16)
    /// Fixed cuts dividing the bar into this many equal parts, so a scale
    /// other than five minutes cannot be read as the portal scale.
    var segments: Int = 1

    private struct Layer {
        let end: Date
        let colour: Color
    }

    /// Back to front: the furthest band, then each nearer band's cut and
    /// the band itself.
    private var layers: [Layer] {
        var layers: [Layer] = []
        for (index, band) in bands.enumerated().reversed() {
            if index < bands.count - 1 {
                layers.append(Layer(end: band.end.addingTimeInterval(cutSeconds), colour: cutColour))
            }
            layers.append(Layer(end: band.end, colour: band.colour))
        }
        return layers
    }

    var body: some View {
        // No geometry reader: a Live Activity lays its views out in passes
        // where one is placed at no finite position.
        ZStack(alignment: .leading) {
            Capsule().fill(trackColour)
            ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                layer.colour.mask {
                    SystemBarMask(interval: layer.end.addingTimeInterval(-scale)...layer.end, thickness: thickness)
                }
            }
            if segments > 1 {
                HStack(spacing: 0) {
                    ForEach(0..<segments, id: \.self) { index in
                        if index > 0 { Rectangle().fill(cutColour).frame(width: 1.75) }
                        Color.clear
                    }
                }
            }
        }
        .frame(height: thickness)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// The system's linear bar as an alpha mask of its fill alone. A range that
/// has already ended draws an empty bar.
private struct SystemBarMask: View {
    let interval: ClosedRange<Date>
    let thickness: CGFloat

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(.white)
        .scaleEffect(x: 1, y: thickness / 4, anchor: .center)
        .frame(height: thickness)
        .background(Color.black)
        .compositingGroup()
        .contrast(4)
        .luminanceToAlpha()
    }
}
