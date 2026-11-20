import SwiftUI

enum AppTab: Hashable {
    case map, scan, groups, profile
}

/// Owns tab selection. Scan is a real tab holding the camera (feedback round 4: the tab bar's glass stays on
/// it); closing the scanner goes back to the tab the user came from.
@Observable @MainActor
final class MainTabModel {
    private(set) var selectedTab: AppTab
    /// Where closing the scanner goes back to.
    private(set) var tabBeforeScan: AppTab = .map
    /// The Groups tab's navigation, so a crew joined from a link can be opened from outside the tab.
    var groupsPath: [CrewRoute] = []
    /// Bumped when crews change outside the Groups tab (joined from a link).
    private(set) var crewsChangedCount = 0
    /// Bumped whenever the scanner closes, so screens that list scans refresh.
    private(set) var scannerClosedCount = 0
    /// People waiting for your answer, as a badge on the Profile tab.
    var followRequests = 0
    /// How your bar suggestions and reports turned out, shown one at a time (feedback round 6).
    var tipNotices: [MapTipNotice] = []
    /// Messages from the founders (a warning, or that a post was removed), shown one at a time (phase 09).
    var founderNotices: [UserNotice] = []

    init(selectedTab: AppTab = .map) {
        self.selectedTab = selectedTab
    }

    /// The scanner's X or Done: back to where the user was.
    func closeScanner() {
        select(tabBeforeScan)
    }

    /// Opens a plan from a tapped reminder, over whatever was on screen.
    func showEvent(_ link: EventLink) {
        select(.groups)
        groupsPath = [.crew(link.crewId), .event(eventId: link.eventId, crewId: link.crewId)]
    }

    /// Shows a crew that was just joined from an invite link.
    func showCrew(_ id: UUID) {
        crewsChangedCount += 1
        select(.groups)
        groupsPath = [.crew(id)]
    }

    func select(_ tab: AppTab) {
        guard tab != selectedTab else { return }
        if tab == .scan {
            tabBeforeScan = selectedTab
        } else if selectedTab == .scan {
            // Leaving the scanner: screens that list scans refresh.
            scannerClosedCount += 1
        }
        selectedTab = tab
    }
}

/// The signed-in app: four tabs (the scanner is one of them) and the join sheet for invite links.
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
                ScanTab(isActive: model.selectedTab == .scan, userId: profile.id, onClose: model.closeScanner)
            }
            Tab("Groups", systemImage: "person.3", value: AppTab.groups) {
                GroupsListView(
                    profile: profile,
                    path: $model.groupsPath,
                    refreshToken: model.scannerClosedCount + model.crewsChangedCount
                )
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView(profile: profile, refreshToken: model.scannerClosedCount) { model.followRequests = $0 }
            }
            .badge(model.followRequests)
        }
        .tint(.foam)
        // Reminders follow the server: a plan moved or cancelled elsewhere is caught up when the app opens.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await environment.reminders.sync(userId: profile.id)
            if let social = try? await environment.social.profile(userId: profile.id) {
                model.followRequests = social.pendingRequests
            }
            await environment.contentFilter.load(from: environment.moderation)
            if model.founderNotices.isEmpty, let notices = try? await environment.moderation.notices(), !notices.isEmpty {
                model.founderNotices = notices
                try? await environment.moderation.markNoticesSeen(notices.map(\.id))
            }
            if model.tipNotices.isEmpty, let notices = try? await environment.bars.mapTipNotices(), !notices.isEmpty {
                model.tipNotices = notices
                // Marked seen once fetched: each outcome is told once, even if the app closes before it's read.
                try? await environment.bars.markMapTipNoticesSeen(notices.map(\.id))
                // An approved or rejected suggestion changes the map: reload it now.
                environment.barsRefreshToken += 1
            }
        }
        // Set the camera up while the user looks at the map, so the first tap on Scan only starts the feed.
        .task {
            try? await Task.sleep(for: .seconds(1))
            await environment.camera.prepare()
        }
        // A tapped reminder, including one that launched the app.
        .task(id: environment.reminders.openedEvent) {
            guard let link = environment.reminders.openedEvent else { return }
            environment.reminders.openedEvent = nil
            model.showEvent(link)
        }
        // A tapped "custom round is over" notice opens the crew, where the owner picks what's next.
        .task(id: environment.reminders.openedCrew) {
            guard let crewId = environment.reminders.openedCrew else { return }
            environment.reminders.openedCrew = nil
            model.showCrew(crewId)
        }
        .alert(
            model.tipNotices.first?.title ?? "",
            isPresented: Binding(get: { !model.tipNotices.isEmpty }, set: { if !$0, !model.tipNotices.isEmpty { model.tipNotices.removeFirst() } }),
            presenting: model.tipNotices.first
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        .alert(
            model.founderNotices.first?.title ?? "",
            isPresented: Binding(
                get: { model.tipNotices.isEmpty && !model.founderNotices.isEmpty },
                set: { if !$0, !model.founderNotices.isEmpty { model.founderNotices.removeFirst() } }
            ),
            presenting: model.founderNotices.first
        ) { _ in
            Button("OK", role: .cancel) {}
            Link("Terms of Use", destination: Legal.termsURL)
        } message: { notice in
            Text(notice.message)
        }
        .sensoryFeedback(trigger: model.tipNotices.first?.id) { _, _ in
            guard let notice = model.tipNotices.first else { return nil }
            return notice.outcome == .confirmed ? Haptics.success : .warning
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

/// The Scan tab. Opening it has to feel instant (feedback round 5): the scanner stays mounted with a ready
/// model, the camera was configured ahead of time (`CameraController.prepare`) and keeps running for a few
/// seconds after leaving. A fresh scanner is set up just after the user leaves, off screen, except that a scan
/// still being scored is kept, so its result is there when they come back.
private struct ScanTab: View {
    let isActive: Bool
    let userId: UUID
    let onClose: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var model: ScanModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                ScanFlowView(model: model, isActive: isActive, onClose: onClose)
                    .id(ObjectIdentifier(model))
            }
        }
        .onAppear { if model == nil { model = makeModel() } }
        .task(id: isActive) {
            guard !isActive else { return }
            // Wait for the tab bar's move to finish before building anything.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let model, model.hasStarted else { return }
            if [.uploading, .analysing].contains(model.phase) { return }
            self.model = makeModel()
        }
    }

    private func makeModel() -> ScanModel {
        ScanModel(
            scans: environment.scans,
            bars: environment.bars,
            location: environment.location,
            store: environment.store,
            userId: userId,
            camera: environment.camera,
            groups: environment.groups
        )
    }
}

#Preview {
    let environment = AppEnvironment.mockSignedIn()
    MainTabView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}
