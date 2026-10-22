import SwiftUI

/// Placeholder until phase 03 brings the real map.
struct MapPlaceholderView: View {
    var body: some View {
        NavigationStack {
            EmptyState(
                systemImage: "map",
                title: "The map is on its way",
                message: "Bars that pour a proper stout will show up here."
            )
            .screenBackground()
            .navigationTitle("Map")
        }
    }
}

#Preview {
    MapPlaceholderView()
        .previewEnvironment()
}
