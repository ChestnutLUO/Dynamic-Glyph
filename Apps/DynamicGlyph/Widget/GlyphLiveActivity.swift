import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GlyphWidgetBundle: WidgetBundle {
    var body: some Widget {
        GlyphLiveActivity()
        StartControl()
        SummaryWidget()
    }
}

/// The Dynamic Island and Lock Screen surfaces: `GlyphActivityViews` in the
/// system's regions. The Lock Screen draws the whole content; the Island
/// draws its `islandContent` (Show on the Island).
struct GlyphLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlyphActivityAttributes.self) { context in
            GlyphActivityViews(state: context.state, isStale: context.isStale).lockScreen
                .padding()
                .activityBackgroundTint(Color.black.opacity(0.65))
        } dynamicIsland: { context in
            let views = GlyphActivityViews(island: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { views.expandedLeading }
                DynamicIslandExpandedRegion(.trailing) { views.expandedTrailing }
                DynamicIslandExpandedRegion(.center) { views.expandedCenter }
                DynamicIslandExpandedRegion(.bottom) { views.expandedBottom }
            } compactLeading: {
                views.compactLeading
            } compactTrailing: {
                views.compactTrailing
            } minimal: {
                views.minimal
            }
            .keylineTint(views.keylineColour)
        }
    }
}
