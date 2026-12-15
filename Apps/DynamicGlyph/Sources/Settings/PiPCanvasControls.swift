import SwiftUI
import GlyphRecognition

/// Width, height and sharpness of the floating window's canvas: preset shapes
/// and sharpness that apply at once, matching first-run setup.
struct PiPCanvasControls: View {
    @ObservedObject var pip: GlyphPiPController

    private static let shapes = PiPCanvasConfiguration.presets.sorted { $0.aspectRatio < $1.aspectRatio }

    private var canvas: PiPCanvasConfiguration { pip.canvas }

    private func hasShape(of other: PiPCanvasConfiguration) -> Bool {
        canvas.width == other.width && canvas.height == other.height
    }

    private var shapeIndex: Binding<Double> {
        Binding(get: {
            let index = Self.shapes.firstIndex(where: hasShape(of:)) ?? Self.shapes.indices.min {
                abs(Self.shapes[$0].aspectRatio - canvas.aspectRatio) < abs(Self.shapes[$1].aspectRatio - canvas.aspectRatio)
            } ?? 0
            return Double(index)
        }, set: { value in
            let shape = Self.shapes[min(Self.shapes.count - 1, max(0, Int(value.rounded())))]
            let updated = PiPCanvasConfiguration(width: shape.width, height: shape.height, resolution: canvas.resolution)
            if updated != canvas { pip.applyCanvas(updated) }
        })
    }

    private var resolutionBinding: Binding<Double> {
        Binding(get: { Double(canvas.resolution) }, set: { value in
            let updated = PiPCanvasConfiguration(width: canvas.width, height: canvas.height,
                                                 resolution: Int(value.rounded()))
            if updated != canvas { pip.applyCanvas(updated) }
        })
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                IdleWindowPicture(pip: pip)
                    .aspectRatio(canvas.aspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Shape").font(.subheadline)
                        Spacer()
                        Text(verbatim: Self.ratio(canvas)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    SteppedSlider(value: shapeIndex, range: 0...Double(Self.shapes.count - 1),
                                  tickName: { Self.ratio(Self.shapes[Int($0.rounded())]) }) {
                        Text("Shape")
                    }
                    SliderTickLabels(labels: Self.shapes.map(Self.ratio))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Sharpness").font(.subheadline)
                        Spacer()
                        Text(verbatim: "\(canvas.resolution)× · \(canvas.pixelWidth)×\(canvas.pixelHeight) px")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    SteppedSlider(value: resolutionBinding, range: 1...3, tickName: { "\(Int($0.rounded()))×" }) {
                        Text("Sharpness")
                    }
                    SliderTickLabels(labels: ["1×", "2×", "3×"])
                }
                if canvas != .standard {
                    Button("Reset") {
                        pip.applyCanvas(.standard)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Shape and sharpness")
        }
    }

    private static func ratio(_ canvas: PiPCanvasConfiguration) -> String {
        let value = canvas.aspectRatio
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded)):1" : "\(rounded):1"
    }
}
