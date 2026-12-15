import SwiftUI

/// Home's card of long-cooldown reminders, so the time left can be checked
/// or a reminder cancelled without going to Settings: reminders still to go
/// off, reminders the system holds that no group lists, and missed questions
/// with `Remind me`, nearest first. Groups the player declined or cancelled
/// stay in the Settings list only, so cancelling here takes its row away at
/// once. A reminder is cancelled by swiping its row left, from its context
/// menu or with VoiceOver. Hidden when it has no row.
struct LongCooldownRemindersCard: View {
    @ObservedObject var engine: CaptureEngine

    /// Rows shown before "Show all".
    static let inlineRows = 3

    @State private var showsAll = false
    /// The row swiped open on its Cancel button, if any: one at a time.
    @State private var openRowID: String?

    private enum Row: Identifiable {
        case group(LongCooldownCluster)
        case orphan(ReminderScheduler.Pending)

        var id: String {
            switch self {
            case .group(let cluster): return "group-\(cluster.id)"
            case .orphan(let pending): return "orphan-\(pending.requestID)"
            }
        }

        /// When it goes off; an orphan of unknown time goes last.
        var time: Date {
            switch self {
            case .group(let cluster): return cluster.firstEnd
            case .orphan(let pending): return pending.fire ?? .distantFuture
            }
        }
    }

    private var rows: [Row] {
        let groups = engine.longCooldownClusters.filter(\.isShownOnHome).map(Row.group)
        return (groups + engine.orphanReminders.map(Row.orphan)).sorted { $0.time < $1.time }
    }

    var body: some View {
        let rows = rows
        if !rows.isEmpty {
            let shown = showsAll ? rows : Array(rows.prefix(Self.inlineRows))
            VStack(alignment: .leading, spacing: 10) {
                Label("Reminders", systemImage: "alarm")
                    .font(.headline)
                ForEach(shown) { row in
                    switch row {
                    case .group(let cluster) where cluster.isScheduled:
                        SwipeToCancel(openID: $openRowID, id: row.id) {
                            engine.cancelLongCooldownReminder(cluster.id)
                        } content: {
                            LongCooldownReminderRow(engine: engine, cluster: cluster)
                        }
                    case .group(let cluster):
                        LongCooldownReminderRow(engine: engine, cluster: cluster)
                    case .orphan(let pending):
                        SwipeToCancel(openID: $openRowID, id: row.id) {
                            engine.cancelOrphanReminder(pending)
                        } content: {
                            OrphanReminderRow(engine: engine, pending: pending)
                        }
                    }
                    if row.id != shown.last?.id { Divider() }
                }
                if rows.count > Self.inlineRows {
                    Button {
                        withAnimation { showsAll.toggle(); openRowID = nil }
                    } label: {
                        Text(showsAll ? LocalizedStringResource("Show less")
                                      : LocalizedStringResource("Show all (\(rows.count))",
                                                                comment: "Home, reminders card: shows every reminder. The placeholder is how many there are."))
                    }
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            // A tap anywhere else on the card closes an open row; the rows'
            // own taps and buttons come first.
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { openRowID = nil } }
            .onChange(of: rows.map(\.id)) { _, ids in
                if let open = openRowID, !ids.contains(open) { openRowID = nil }
            }
        }
    }
}

/// A row of Home's card that a leftward swipe opens on a Cancel button, as a
/// list row's swipe action would: a `ScrollView` has none. Only a clearly
/// horizontal drag moves it, decided once per drag, and the drag runs beside
/// the page's scrolling, never in its place. A tap on the open row, another
/// row opening, a tap elsewhere on the card or the cancel closes it.
private struct SwipeToCancel<Content: View>: View {
    @Binding var openID: String?
    let id: String
    let cancel: () -> Void
    @ViewBuilder let content: Content

    /// The drag's width since it was taken as horizontal.
    @State private var drag: CGFloat = 0
    /// The drag's direction, once it has moved far enough to tell.
    @State private var horizontal: Bool?

    private static var buttonWidth: CGFloat { 88 }
    /// A drag is horizontal when it moved this many times further across
    /// than up or down.
    private static var horizontalRatio: CGFloat { 2 }

    private var isOpen: Bool { openID == id }

    var body: some View {
        let base: CGFloat = isOpen ? -Self.buttonWidth : 0
        let offset = min(0, max(-Self.buttonWidth * 1.3, base + drag))
        ZStack(alignment: .trailing) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .offset(x: offset)
                .onTapGesture { if isOpen { withAnimation(.snappy) { openID = nil } } }
            if offset < 0 {
                Button {
                    withAnimation(.snappy) { openID = nil }
                    cancel()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "bell.slash")
                        Text("Cancel reminder")
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(width: -offset)
                    .frame(maxHeight: .infinity)
                    .background(Color.red, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .clipped()
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if horizontal == nil {
                        horizontal = abs(value.translation.width)
                            > abs(value.translation.height) * Self.horizontalRatio
                    }
                    guard horizontal == true else { return }
                    drag = value.translation.width
                }
                .onEnded { value in
                    defer { horizontal = nil }
                    guard horizontal == true else { return }
                    let opens = base + value.predictedEndTranslation.width < -Self.buttonWidth / 2
                    withAnimation(.snappy) {
                        if opens {
                            openID = id
                        } else if isOpen {
                            openID = nil
                        }
                        drag = 0
                    }
                }
        )
    }
}
