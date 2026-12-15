import SwiftUI
import GlyphRecognition

/// What changed in the versions given, newest first: new features as cards,
/// each with its own setting, then improvements and fixes as short lines.
/// A part with nothing in it is left out. The settings write the same
/// preferences Settings does; closing the screen turns nothing on.
struct WhatsNewView: View {
    @ObservedObject var engine: CaptureEngine
    let releases: [WhatsNewRelease]
    var onClose: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var longCooldownSetup: LongCooldownSetupReason?

    /// The Island can show what capture reads: chosen, and Live Activities on.
    private var usesIsland: Bool { engine.liveActivityEnabled && engine.activity.areActivitiesEnabled }

    /// Whether `item`'s text for the Island holds: the next hack reminder's
    /// says the Island opens with a sound, which "Alert on the Dynamic
    /// Island" turns off.
    private func promisesIsland(_ item: WhatsNewItem) -> Bool {
        if case .nextHackReminder? = item.setting { return usesIsland && engine.nextHackReminderAlerts }
        return usesIsland
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(releases) { release in
                        section(release, showsVersion: releases.count > 1)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onClose()
                    dismiss()
                } label: {
                    Text("Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
            .navigationTitle(title)
        }
        .interactiveDismissDisabled()
        .sheet(item: $longCooldownSetup) { reason in
            LongCooldownSetupView(engine: engine, turnsOn: reason == .turningOn)
        }
    }

    private var title: Text {
        if releases.count == 1, let only = releases.first {
            return Text("What's new in \(only.version.description)",
                        comment: "Title of the screen listing a version's changes. The placeholder is the version, such as 1.3.5.")
        }
        return Text("What's new", comment: "Title of the screen listing the changes of several versions.")
    }

    @ViewBuilder
    private func section(_ release: WhatsNewRelease, showsVersion: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if showsVersion {
                Text("Version \(release.version.description)",
                     comment: "What's New, above one version's changes when several versions are listed.")
                    .font(.title3.bold())
            }
            let features = release.items(.new).filter(isForThisPlayer)
            if !features.isEmpty {
                ForEach(features) { item in card(item) }
            }
            lines(release.items(.improvement), heading: Text("Improvements", comment: "What's New, heading of the improvements."))
            lines(release.items(.fix), heading: Text("Fixes", comment: "What's New, heading of the fixes."))
        }
    }

    private func isForThisPlayer(_ item: WhatsNewItem) -> Bool {
        switch item.audience {
        case .everyone: return true
        case .islandAndWindow: return usesIsland && engine.pipEnabled
        }
    }

    private func card(_ item: WhatsNewItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                Text(item.title).font(.headline)
            }
            if let text = promisesIsland(item) ? item.body : (item.bodyWithoutIsland ?? item.body) {
                Text(text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let setting = item.setting {
                settingControl(setting)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func settingControl(_ setting: WhatsNewItem.Setting) -> some View {
        switch setting {
        case .longCooldownReminders:
            if engine.longCooldownRemindersEnabled {
                Label("Long cooldown reminders are on.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Set up reminders…") { longCooldownSetup = .changing }
                    .buttonStyle(.bordered)
            } else {
                Button("Set up reminders…") { longCooldownSetup = .turningOn }
                    .buttonStyle(.bordered)
            }
        case .nextHackReminder:
            Toggle("Next hack reminder", isOn: $engine.nextHackReminderEnabled)
        case .islandDisplayMode:
            // Outside a form a menu picker shows only its value: the label
            // goes beside it.
            LabeledContent("Show on the Island") {
                Picker("Show on the Island", selection: Binding(
                    get: { engine.activity.islandDisplayMode },
                    set: { engine.activity.islandDisplayMode = $0 })) {
                    ForEach(IslandDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private func lines(_ items: [WhatsNewItem], heading: Text) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                heading.font(.headline)
                ForEach(items) { item in
                    Label {
                        Text(item.title).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: item.symbol).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
