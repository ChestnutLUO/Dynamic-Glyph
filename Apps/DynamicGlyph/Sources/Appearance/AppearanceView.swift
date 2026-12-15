import SwiftUI

/// Settings › Appearance: the app icons and colour themes as tile grids,
/// free for everyone. Every tile applies at once.
struct AppearanceView: View {
    @Environment(AppearanceStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
              count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
    }

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(AppIconChoice.allCases) { choice in
                        AppearanceTile(name: choice.name, isSelected: store.iconChoice == choice,
                                       outline: .rounded,
                                       action: { Task { await store.setIcon(choice) } }) {
                            AppIconPreview(choice: choice, size: 58)
                        }
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 14)
            } header: {
                Text("App Icon", comment: "Appearance: the app icon section.")
            }
            Section {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(AppTheme.allCases) { theme in
                        AppearanceTile(name: theme.name, isSelected: store.theme == theme,
                                       outline: .circle,
                                       action: { store.setTheme(theme) }) {
                            ThemeSwatch(theme: theme, size: 52)
                        }
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 14)
            } header: {
                Text("Theme", comment: "Appearance: the colour theme section.")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.refreshIconChoice() }
    }
}
