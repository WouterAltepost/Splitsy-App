import SwiftUI

@Observable @MainActor
final class ProfileModel {
    private(set) var isSigningOut = false
    var isSignOutConfirmationPresented = false

    private let session: SessionModel

    init(session: SessionModel) {
        self.session = session
    }

    func signOut() async {
        isSigningOut = true
        defer { isSigningOut = false }
        await session.signOut()
    }
}

/// The Profile tab: header, scan history and Sign out. Stats arrive in phase 06.
struct ProfileView: View {
    let profile: Profile
    /// Changes when the history may be stale (the scanner just closed).
    var refreshToken = 0

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var model: ProfileModel?
    @State private var history: ScanHistoryModel?
    @Namespace private var scanTransition

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    header
                    statsPlaceholder
                    if let history {
                        ScanHistoryGrid(model: history, namespace: scanTransition)
                    }
                    signOutButton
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
            .refreshable { await history?.load() }
            #if DEBUG
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        DebugSettingsView(model: DebugSettingsModel(health: environment.health))
                    } label: {
                        Image(systemName: "ladybug")
                    }
                    .accessibilityLabel("Debug settings")
                }
            }
            #endif
        }
        .onAppear {
            if model == nil { model = ProfileModel(session: session) }
            if history == nil { history = ScanHistoryModel(service: environment.scans, userId: profile.id) }
        }
        .task(id: "\(history == nil)-\(refreshToken)") { await history?.load() }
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

    private var statsPlaceholder: some View {
        Card {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: "chart.bar")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foamMuted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Your stats will show here")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text("Personal best, perfect splits and your recent average, once you start scanning.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var signOutButton: some View {
        if let model {
            @Bindable var model = model
            SecondaryButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", isLoading: model.isSigningOut) {
                model.isSignOutConfirmationPresented = true
            }
            .confirmationDialog("Sign out of GSPOT?", isPresented: $model.isSignOutConfirmationPresented, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await model.signOut() }
                }
            } message: {
                Text("Your scans and crews stay safe. Sign back in with your email any time.")
            }
        }
    }
}

/// Stand-in for the phase 05 join sheet: confirms an invite link was received and kept.
struct PendingInviteSheet: View {
    let code: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Spacing.l) {
            EmptyState(
                systemImage: "person.3",
                title: "Invite \(code) saved",
                message: "Groups are coming soon. We'll keep your code, so you can join this crew as soon as they land."
            )
            PrimaryButton("Got it") { dismiss() }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
        }
        .presentationDetents([.medium])
        .presentationBackground(Color.surfaceRaised)
    }
}

#Preview("Profile") {
    let environment = AppEnvironment.mockSignedIn()
    ProfileView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}

#Preview("Invite sheet") {
    Color.stout
        .sheet(isPresented: .constant(true)) { PendingInviteSheet(code: "XK7P2Q") }
        .preferredColorScheme(.dark)
}
