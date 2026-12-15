import SwiftUI
import GlyphRecognition

/// Gear breakdown for the shown period, opened by tapping `ItemsDroppedCard`.
struct GearStatisticsView: View {
    let statistics: HackStatistics
    let dateLine: String
    let showsAccuracy: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: dateLine)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if statistics.hasGear {
                    Section {
                        GearTotalsView(statistics: statistics)
                    } header: {
                        Text("Gear")
                    }
                }
                if !statistics.keyCommandRows.isEmpty {
                    Section {
                        KeyCommandTable(rows: statistics.keyCommandRows)
                    } header: {
                        Text("By command")
                    }
                }
                if showsAccuracy && statistics.hasGear {
                    Section {
                        SummaryValueRow(title: "Gear read in full", value: "\(statistics.gearComplete)")
                        SummaryValueRow(title: "Gear partly read", value: "\(statistics.gearPartial)")
                        SummaryValueRow(title: "Gear not read", value: "\(statistics.gearNotRead)")
                    } header: {
                        Text("Reading accuracy")
                    }
                }
            }
            .navigationTitle("Items dropped")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Hack breakdown for the shown period, opened by tapping `HacksCard`:
/// activity over time, breakdowns by length and command, and one unified
/// Glyph section instead of repeating the overview card's figures and charts.
struct HackStatisticsView: View {
    private enum GlyphSort: String, CaseIterable, Identifiable {
        case weakest
        case slowest
        case all
        var id: String { rawValue }
    }

    let statistics: HackStatistics
    let dateLine: String
    let showsAccuracy: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var glyphSort: GlyphSort = .weakest

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: dateLine)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let best = statistics.bestHackingBonus {
                        SummaryValueRow(title: "Best Hacking Bonus", value: "\(best)%")
                    }
                    SummaryValueRow(title: "Glyphs accepted",
                                    value: share(statistics.glyphsAccepted, of: statistics.glyphsJudged))
                }
                if statistics.hacks > 0 {
                    Section {
                        ActivityChart(statistics: statistics)
                            .padding(.vertical, 4)
                    } header: {
                        Text(statistics.hourly ? LocalizedStringResource("Hacks per hour") : LocalizedStringResource("Hacks per day"))
                    }
                }
                if !statistics.lengthRows.isEmpty {
                    Section {
                        LengthTable(rows: statistics.lengthRows)
                    } header: {
                        Text("By hack length")
                    }
                }
                if !statistics.speedCommandRows.isEmpty {
                    Section {
                        SpeedCommandTable(rows: statistics.speedCommandRows)
                    } header: {
                        Text("By command")
                    }
                }
                if !statistics.onlyDrops {
                    glyphsSection
                }
                if showsAccuracy && !statistics.onlyDrops {
                    Section {
                        SummaryValueRow(title: "Result screens read in full", value: "\(statistics.resultsComplete)")
                        SummaryValueRow(title: "Result screens partly read", value: "\(statistics.resultsPartial)")
                        SummaryValueRow(title: "No result screen seen", value: "\(statistics.resultsNotSeen)")
                        SummaryValueRow(title: "The app's check agreed with the game", value: "\(statistics.checkAgreements)")
                        SummaryValueRow(title: "The app's check disagreed", value: "\(statistics.checkDisagreements)")
                    } header: {
                        Text("Reading accuracy")
                    }
                }
            }
            .navigationTitle("Hacks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var availableGlyphModes: [GlyphSort] {
        var modes: [GlyphSort] = []
        if !statistics.weakestGlyphs.isEmpty { modes.append(.weakest) }
        if !statistics.drawTimeGlyphs.isEmpty { modes.append(.slowest) }
        modes.append(.all)
        return modes
    }

    private var activeGlyphMode: GlyphSort {
        availableGlyphModes.contains(glyphSort) ? glyphSort : .all
    }

    private var glyphsSection: some View {
        Section {
            if availableGlyphModes.count > 1 {
                Picker("Glyph view", selection: $glyphSort) {
                    if !statistics.weakestGlyphs.isEmpty {
                        Text("Weakest").tag(GlyphSort.weakest)
                    }
                    if !statistics.drawTimeGlyphs.isEmpty {
                        Text("Drawing time").tag(GlyphSort.slowest)
                    }
                    Text("All").tag(GlyphSort.all)
                }
                .pickerStyle(.segmented)
            }
            switch activeGlyphMode {
            case .weakest:
                WeakestGlyphsChart(glyphs: statistics.weakestGlyphs)
                    .padding(.vertical, 4)
            case .slowest:
                DrawTimeChart(glyphs: statistics.drawTimeGlyphs)
                    .padding(.vertical, 4)
            case .all:
                if statistics.glyphs.isEmpty {
                    Text("No Glyph verdicts read.").foregroundStyle(.secondary)
                }
                ForEach(statistics.glyphs) { line in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: line.glyph)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(verbatim: share(line.accepted, of: line.judged)).monospacedDigit()
                            if let seconds = line.medianDrawSeconds {
                                Text(drawTime(seconds, timed: line.drawTimes.count))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Glyphs")
        }
    }

    /// "0.6 s median, 3 timed"
    private func drawTime(_ seconds: Double, timed: Int) -> String {
        let time = Duration.seconds(seconds).formatted(
            .units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1)))
        return String(localized: "\(time) median, \(timed) timed",
                      comment: "Statistics, one Glyph: median drawing time, then how many attempts were timed.")
    }

    /// "45 of 49 · 92%", or a dash when nothing was judged.
    private func share(_ part: Int, of whole: Int) -> String {
        guard let percent = HackStatistics.percent(part, of: whole) else { return "—" }
        let count = String(localized: "\(part) of \(whole)", comment: "Statistics: a count out of a total, such as Glyphs accepted out of those judged.")
        return "\(count) · \(percent)%"
    }
}

private struct SummaryValueRow: View {
    let title: LocalizedStringResource
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(verbatim: value).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// One row per hack length, and per portal level under a length several
/// levels share.
private struct LengthTable: View {
    let rows: [HackStatistics.LengthRow]

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Glyphs").gridColumnAlignment(.leading)
                Text("Hacks")
                Text("Sec/Glyph")
                Text("Hacking")
                Text("Speed")
                Text("Accepted")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                GridRow {
                    Group {
                        if let level = row.level {
                            Text(verbatim: "L\(level)").padding(.leading, 12).foregroundStyle(.secondary)
                        } else {
                            Text(verbatim: "\(row.glyphs)").bold()
                        }
                    }
                    .gridColumnAlignment(.leading)
                    Text(row.hacks, format: .number)
                    Text(verbatim: row.secondsPerGlyph.map(StatisticsFormat.seconds) ?? "—")
                    Text(verbatim: row.hacking.map { "\($0)%" } ?? "—")
                    Text(verbatim: row.speed.map { "\($0)%" } ?? "—")
                    Text(verbatim: row.accepted.map { "\($0)%" } ?? "—")
                }
                .font(row.level == nil ? .callout : .caption)
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }
}

extension HackStatistics.CommandGroup {
    var label: String {
        switch self {
        case .command(.simple): return String(localized: "Simple", comment: "Statistics: the SIMPLE HACK command.")
        case .command(.complex): return String(localized: "Complex", comment: "Statistics: the COMPLEX HACK command.")
        case .command(.requestKey): return String(localized: "Request key")
        case .command(.noKey): return String(localized: "No key")
        case .command(.keysOnly): return String(localized: "Keys only")
        case .none: return String(localized: "None", comment: "Statistics: hacks with no command notice seen.")
        case .uncertain: return String(localized: "Uncertain", comment: "Statistics: hacks whose command may have been missed.")
        case .drone: return String(localized: "Drone", comment: "Statistics: drone hacks, which can't get keys.")
        }
    }
}

/// Bonuses by presentation speed: Complex shows Glyphs faster, so compare
/// its bonuses with Simple's rather than mixing them.
private struct SpeedCommandTable: View {
    let rows: [HackStatistics.SpeedCommandRow]

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Command").gridColumnAlignment(.leading)
                Text("Hacks")
                Text("Hacking")
                Text("Speed")
                Text("Accepted")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                GridRow {
                    Text(verbatim: row.group.label).lineLimit(1).fixedSize().gridColumnAlignment(.leading)
                    Text(row.hacks, format: .number)
                    Text(verbatim: row.hacking.map { "\($0)%" } ?? "—")
                    Text(verbatim: row.speed.map { "\($0)%" } ?? "—")
                    Text(verbatim: row.accepted.map { "\($0)%" } ?? "—")
                }
                .font(.callout).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Keys and other items per hack by key command, with how many hacks were
/// measured.
private struct KeyCommandTable: View {
    let rows: [HackStatistics.KeyCommandRow]

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Key request").gridColumnAlignment(.leading)
                Text("Measured")
                Text("Keys/hack")
                Text("Other/hack")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                GridRow {
                    Text(verbatim: row.group.label).lineLimit(1).fixedSize().gridColumnAlignment(.leading)
                    Text("\(row.measured) of \(row.hacks)", comment: "Statistics: a count out of a total, such as Glyphs accepted out of those judged.")
                    Text(verbatim: row.keysPerHack.map(Self.perHack) ?? "—")
                    Text(verbatim: row.otherItemsPerHack.map(Self.perHack) ?? "—")
                }
                .font(.callout).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    static func perHack(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
}
