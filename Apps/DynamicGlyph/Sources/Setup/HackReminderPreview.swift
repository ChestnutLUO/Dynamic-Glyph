import SwiftUI
import UIKit

/// The next hack reminder as it will look, for setup's hack reminder page: a
/// portal's cooldown counting down in a ten-second loop, opening the Dynamic
/// Island (or turning the floating window's edge orange) in its last five
/// seconds, then Ready. With Reduce Motion on it stays still, at the alert.
/// Drawn for the eye only: the page's words say the same to VoiceOver.
struct HackReminderPreview: View {
    /// The Island can show it; otherwise the floating window does.
    let usesIsland: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let loop = 10
    private static let alertSeconds = 5

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = reduceMotion
                ? Self.alertSeconds
                : Self.loop - 1 - Int(context.date.timeIntervalSinceReferenceDate.rounded(.down)) % Self.loop
            Group {
                if usesIsland { island(left: left) } else { window(left: left) }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: left <= Self.alertSeconds)
            .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .accessibilityHidden(true)
    }

    private func time(_ left: Int) -> Text {
        left == 0
            ? Text("Ready", comment: "Live Activity: a portal's cooldown has just ended and it can be hacked again. Shown for three seconds.")
            : Text(verbatim: "0:0\(left)")
    }

    private func tint(_ left: Int) -> Color {
        left == 0 ? .green : left <= Self.alertSeconds ? .orange : .white
    }

    private func island(left: Int) -> some View {
        let open = left <= Self.alertSeconds
        return HStack {
            Image(systemName: "timer")
            Spacer(minLength: 8)
            time(left).monospacedDigit()
        }
        .font(.system(size: open ? 20 : 13, weight: .semibold))
        .foregroundStyle(tint(left))
        .padding(.horizontal, open ? 22 : 14)
        .frame(width: open ? 230 : 140, height: open ? 64 : 34)
        .background(.black, in: Capsule())
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 8)
    }

    private func window(left: Int) -> some View {
        let fraction = CGFloat(left) / CGFloat(Self.loop - 1)
        let edge: Color = left == 0 ? .green : left <= Self.alertSeconds ? .orange : .accentColor
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.systemGray5))
            GeometryReader { proxy in
                Capsule().fill(edge).frame(width: max(6, proxy.size.width * fraction), height: 5)
            }
            .padding(6)
            time(left)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(left == 0 ? Color.green : left <= Self.alertSeconds ? Color.orange : Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 230, height: 52)
        .frame(maxHeight: .infinity)
    }
}
