import SwiftUI

enum AppTab: Hashable {
    case map, scan, groups, profile
}

/// Owns tab selection. Picking Scan never selects the tab: it presents the scanner over the current tab,
/// so closing the scanner returns the user to where they were.
@Observable @MainActor
final class RootModel {
    private(set) var selectedTab: AppTab = .map
    var isScannerPresented = false

    func select(_ tab: AppTab) {
        if tab == .scan {
            isScannerPresented = true
        } else {
            selectedTab = tab
        }
    }
}

struct RootView: View {
    @State private var model = RootModel()

    var body: some View {
        TabView(selection: Binding(get: { model.selectedTab }, set: { model.select($0) })) {
            Tab("Map", systemImage: "map", value: AppTab.map) {
                MapPlaceholderView()
            }
            Tab("Scan", systemImage: "camera.viewfinder", value: AppTab.scan) {
                Color.stout.ignoresSafeArea()
            }
            Tab("Groups", systemImage: "person.3", value: AppTab.groups) {
                GroupsPlaceholderView()
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfilePlaceholderView()
            }
        }
        .tint(.foam)
        .fullScreenCover(isPresented: $model.isScannerPresented) {
            ScanPlaceholderView()
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    RootView()
        .previewEnvironment()
}
