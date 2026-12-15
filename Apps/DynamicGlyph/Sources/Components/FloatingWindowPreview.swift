import SwiftUI

/// The floating window's live layer, shown only while capturing with the
/// floating window enabled.
///
/// The window opens only from a layer that is in the window hierarchy,
/// including when the player leaves the app from whichever tab is showing.
/// Each tab offers a host, but only the selected tab may attach the shared
/// layer: TabView can retain inactive views in the window hierarchy.
struct FloatingWindowPreview: View {
    @ObservedObject var engine: CaptureEngine
    var showsControls = false

    var body: some View {
        if engine.isCapturing && engine.pipEnabled {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Floating window").font(.subheadline.bold()).foregroundStyle(.secondary)
                    Spacer()
                    if showsControls && engine.pip.isRunning {
                        Button(engine.pip.isActive || engine.pip.isOpening
                               ? LocalizedStringResource("Hide floating window")
                               : LocalizedStringResource("Show floating window")) {
                            if engine.pip.isActive || engine.pip.isOpening { engine.pip.closeWindow() }
                            else { engine.pip.openWindow() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                SampleBufferHostView(layer: engine.pip.layer)
                    .aspectRatio(engine.pip.canvas.aspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Floating window preview")
                if showsControls {
                    if engine.pip.wasDismissedByUser {
                        Text("The floating window was closed. Tap Show to bring it back.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let problem = engine.pip.openingProblem {
                        Text(problem)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}
