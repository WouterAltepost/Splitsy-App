import SwiftUI

enum AppTab: Hashable {
    case map, scan, groups, profile
}

/// Owns tab selection. Picking Scan never selects the tab: it presents the scanner over the current tab,
/// so closing the scanner returns the user to where they were.
@Observable @MainActor
final class MainTabModel {
    private(set) var selectedTab: AppTab
    var isScannerPresented = false

    init(selectedTab: AppTab = .map) {
        self.selectedTab = selectedTab
    }

    func select(_ tab: AppTab) {
        if tab == .scan {
            isScannerPresented = true
        } else {
            selectedTab = tab
        }
    }
}

/// The signed-in app: four tabs, the scanner cover and the invite sheet.
struct MainTabView: View {
    let profile: Profile

    @Environment(SessionModel.self) private var session
    @State private var model: MainTabModel

    init(profile: Profile, initialTab: AppTab = .map) {
        self.profile = profile
        _model = State(initialValue: MainTabModel(selectedTab: initialTab))
    }

    var body: some View {
        @Bindable var session = session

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
                ProfileView(profile: profile)
            }
        }
        .tint(.foam)
        .fullScreenCover(isPresented: $model.isScannerPresented) {
            ScanPlaceholderView()
        }
        .sheet(isPresented: $session.isInviteSheetPresented) {
            if let code = session.pendingInviteCode {
                PendingInviteSheet(code: code)
            }
        }
    }
}

#Preview {
    let environment = AppEnvironment.mockSignedIn()
    MainTabView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}
