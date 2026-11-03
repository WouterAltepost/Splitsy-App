import SwiftUI

/// The Profile tab: header, skill level and stats, badges and scan history. Settings (edit, about, sign out, delete) behind the gear.
struct ProfileView: View {
    let profile: Profile
    /// Changes when the history may be stale (the scanner just closed).
    var refreshToken = 0

    @Environment(AppEnvironment.self) private var environment
    @State private var stats: ProfileStatsModel?
    @State private var history: ScanHistoryModel?
    @State private var badges: BadgesModel?
    @Namespace private var scanTransition

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    header
                    if let stats {
                        ProfileStatsCard(model: stats)
                    }
                    if let badges {
                        BadgesCard(model: badges)
                    }
                    if let history {
                        ScanHistoryGrid(model: history, namespace: scanTransition)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
            }
            .screenBackground()
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Scan.self) { scan in
                ScanDetailView(scan: scan, service: environment.scans)
                    .navigationTransition(.zoom(sourceID: scan.id, in: scanTransition))
            }
            .refreshable { await reload() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView(profile: profile)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .onAppear {
            if stats == nil { stats = ProfileStatsModel(profiles: environment.profiles, userId: profile.id) }
            if history == nil { history = ScanHistoryModel(service: environment.scans, userId: profile.id) }
            if badges == nil { badges = BadgesModel(profiles: environment.profiles, store: environment.store, userId: profile.id) }
        }
        .sheet(item: Binding(get: { badges?.unlocked }, set: { if $0 == nil { badges?.unlockDismissed() } })) { kind in
            BadgeUnlockedSheet(kind: kind) { badges?.unlockDismissed() }
        }
        .task(id: "\(history == nil)-\(refreshToken)") { await reload() }
    }

    private var header: some View {
        VStack(spacing: Spacing.s) {
            Avatar(name: profile.displayName, color: profile.avatarColor, size: .l)
            VStack(spacing: Spacing.xxs) {
                Text(profile.displayName)
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text("@\(profile.username)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.m)
        .accessibilityElement(children: .combine)
    }

    private func reload() async {
        async let stats: Void? = stats?.load()
        async let history: Void? = history?.load()
        async let badges: Void? = badges?.load()
        _ = await (stats, history, badges)
    }
}

#Preview("Profile") {
    let environment = AppEnvironment.mockSignedIn()
    ProfileView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}
