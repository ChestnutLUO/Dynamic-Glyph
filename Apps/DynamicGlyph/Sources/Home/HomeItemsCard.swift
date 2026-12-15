import GlyphRecognition
import SwiftUI

/// Home summary card for item drops: shows all kept drops by default (with a
/// Today/All switch when both differ) and opens Statistics when tapped.
struct HomeItemsCard: View {
    private enum Scope: String, CaseIterable, Identifiable {
        case today
        case all
        var id: String { rawValue }
    }

    @ObservedObject var results: HackResults
    let onOpenStatistics: (StatisticsPeriod) -> Void
    @State private var scope: Scope = .all
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.gameItemLanguage) private var itemLanguage

    var body: some View {
        let now = Date()
        let gearEnabled = results.readsResults && results.readsGear
        let today = HackStatistics(records: results.records, drops: results.drops, period: .today, now: now)
        let all = HackStatistics(records: results.records, drops: results.drops, period: .all, now: now)
        let showsScopePicker = gearEnabled && today.hasGear && all.items > today.items
        let effectiveScope: Scope = {
            if !today.hasGear { return .all }
            if all.items <= today.items { return .today }
            return scope
        }()
        let active = effectiveScope == .today ? today : all

        VStack(alignment: .leading, spacing: 10) {
            Button {
                onOpenStatistics(effectiveScope == .today ? .today : .all)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.title2)
                            .foregroundStyle(.tint)
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("Items dropped").font(.headline)
                                if gearEnabled && active.hasGear && !showsScopePicker {
                                    Text(effectiveScope == .today
                                         ? LocalizedStringResource("Today")
                                         : LocalizedStringResource("All"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let subtitle = subtitle(gearEnabled: gearEnabled, active: active) {
                                subtitle
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.footnote.bold())
                            .foregroundStyle(.tertiary)
                    }
                    if gearEnabled && active.hasGear {
                        iconsRow(active)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsScopePicker {
                Picker("Time range", selection: $scope) {
                    Text("Today").tag(Scope.today)
                    Text("All").tag(Scope.all)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func subtitle(gearEnabled: Bool, active: HackStatistics) -> AnyView? {
        if !gearEnabled {
            return AnyView(
                Text("Off. Tap to turn on reading gear.",
                     comment: "Home items card subtitle when result or gear reading is turned off.")
                    .foregroundStyle(.secondary)
            )
        } else if active.hasGear {
            return AnyView(
                Text(verbatim: GearSummary.displayLine(active))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: GearSummary.line(active)))
            )
        }
        return nil
    }

    @ViewBuilder
    private func iconsRow(_ statistics: HackStatistics) -> some View {
        let shown = statistics.gearRow.shown
        let other = statistics.gearRow.other
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(shown) { group in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: GearSummary.symbol(for: group.item))
                            .foregroundStyle(.tint)
                        GameItemName(item: group.item)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(group.total, format: .number)
                            .bold()
                            .monospacedDigit()
                            .layoutPriority(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: GameLanguage.itemCountLabel(group.total, group.item, shownIn: itemLanguage)))
                }
                if other > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "square.grid.2x2").foregroundStyle(.secondary)
                        Text("Other", comment: "Statistics gear row: all the item kinds not shown on their own.")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(other, format: .number).bold().monospacedDigit().layoutPriority(1)
                    }
                }
            }
            .font(.callout)
        } else {
            HStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, group in
                    if index > 0 { Spacer(minLength: 8) }
                    HStack(spacing: 4) {
                        Image(systemName: GearSummary.symbol(for: group.item))
                            .foregroundStyle(.tint)
                        Text(group.total, format: .number)
                            .monospacedDigit()
                    }
                    .fixedSize()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: GameLanguage.itemCountLabel(group.total, group.item, shownIn: itemLanguage)))
                }
                if other > 0 {
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2").foregroundStyle(.secondary)
                        Text(other, format: .number).monospacedDigit()
                    }
                    .fixedSize()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: StatisticsRangeText.otherItems(other)))
                }
                if shown.count < 4 && other == 0 { Spacer(minLength: 0) }
            }
            .font(.callout)
        }
    }
}
