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
    /// The Groups tab's navigation, so a crew joined from a link can be opened from outside the tab.
    var groupsPath: [CrewRoute] = []
    /// Bumped when crews change outside the Groups tab (joined from a link).
    private(set) var crewsChangedCount = 0
    /// Bumped whenever the scanner closes, so screens that list scans refresh.
    private(set) var scannerClosedCount = 0

    init(selectedTab: AppTab = .map) {
        self.selectedTab = selectedTab
    }

    func scannerDidClose() {
        scannerClosedCount += 1
    }

    /// Opens a plan from a tapped reminder, over whatever was on screen.
    func showEvent(_ link: EventLink) {
        isScannerPresented = false
        selectedTab = .groups
        groupsPath = [.crew(link.crewId), .event(eventId: link.eventId, crewId: link.crewId)]
    }

    /// Shows a crew that was just joined from an invite link.
    func showCrew(_ id: UUID) {
        crewsChangedCount += 1
        selectedTab = .groups
        groupsPath = [.crew(id)]
    }

    func select(_ tab: AppTab) {
        if tab == .scan {
            isScannerPresented = true
        } else {
            selectedTab = tab
        }
    }
}

/// The signed-in app: four tabs, the scanner cover and the join sheet for invite links.
struct MainTabView: View {
    let profile: Profile

    @Environment(SessionModel.self) private var session
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: MainTabModel

    init(profile: Profile, initialTab: AppTab = .map) {
        self.profile = profile
        _model = State(initialValue: MainTabModel(selectedTab: initialTab))
    }

    var body: some View {
        @Bindable var session = session

        TabView(selection: Binding(get: { model.selectedTab }, set: { model.select($0) })) {
            Tab("Map", systemImage: "map", value: AppTab.map) {
                MapTab(me: profile.id)
            }
            Tab("Scan", systemImage: "camera.viewfinder", value: AppTab.scan) {
                Color.stout.ignoresSafeArea()
            }
            Tab("Groups", systemImage: "person.3", value: AppTab.groups) {
                GroupsListView(
                    profile: profile,
                    path: $model.groupsPath,
                    refreshToken: model.scannerClosedCount + model.crewsChangedCount
                )
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView(profile: profile, refreshToken: model.scannerClosedCount)
            }
        }
        .tint(.foam)
        // Reminders follow the server: a plan moved or cancelled elsewhere is caught up when the app opens.
        .task(id: scenePhase) {
            if scenePhase == .active { await environment.reminders.sync(userId: profile.id) }
        }
        // A tapped reminder, including one that launched the app.
        .task(id: environment.reminders.openedEvent) {
            guard let link = environment.reminders.openedEvent else { return }
            environment.reminders.openedEvent = nil
            model.showEvent(link)
        }
        .fullScreenCover(isPresented: $model.isScannerPresented, onDismiss: model.scannerDidClose) {
            ScanFlowView(
                model: ScanModel(
                    scans: environment.scans,
                    bars: environment.bars,
                    location: environment.location,
                    store: environment.store,
                    userId: profile.id
                )
            )
        }
        .sheet(isPresented: $session.isInviteSheetPresented, onDismiss: { session.savePendingInvite(nil) }) {
            if let code = session.pendingInviteCode {
                JoinCrewSheet(model: JoinCrewModel(groups: environment.groups, prefilledCode: code)) { crew in
                    session.isInviteSheetPresented = false
                    model.showCrew(crew.id)
                }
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
