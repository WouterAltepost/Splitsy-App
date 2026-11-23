import SwiftUI

@Observable @MainActor
final class SettingsModel {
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

/// Profile > Settings (SPEC 4.7): edit profile, about, sign out, delete account, and the DEBUG tools.
struct SettingsView: View {
    let profile: Profile

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var model: SettingsModel?
    @State private var openReports = 0
    @State private var isOnBoard: Bool?
    @State private var boardError: String?

    var body: some View {
        List {
            Section {
                NavigationLink {
                    EditProfileScreen(profile: profile)
                } label: {
                    Label("Edit profile", systemImage: "person.crop.circle")
                }
                NavigationLink {
                    AboutView()
                } label: {
                    Label("About and enjoy responsibly", systemImage: "info.circle")
                }
                NavigationLink {
                    BlockedPeopleView(model: BlockedPeopleModel(moderation: environment.moderation, social: environment.social))
                } label: {
                    Label("Blocked people", systemImage: "hand.raised")
                }
            }

            Section {
                Toggle(isOn: Binding(get: { isOnBoard ?? profile.onGlobalLeaderboard }, set: { isOn in
                    Task { await setOnBoard(isOn) }
                })) {
                    Label("Show me on the Splitsy leaderboard", systemImage: "trophy")
                }
            } footer: {
                Text(boardError ?? "Everyone on Splitsy, ranked by points each month. Switched off, you're left out of it.")
                    .foregroundStyle(boardError == nil ? Color.foamMuted : Color.ruby)
            }

            if profile.isAdmin {
                Section {
                    NavigationLink {
                        AdminReportsView(model: AdminReportsModel(moderation: environment.moderation))
                    } label: {
                        HStack {
                            Label("Reports", systemImage: "flag")
                            Spacer()
                            if openReports > 0 {
                                Text("\(openReports)")
                                    .textStyle(.caption)
                                    .foregroundStyle(.stout)
                                    .padding(.horizontal, Spacing.xs)
                                    .background(Color.gold, in: Capsule())
                            }
                        }
                    }
                } header: {
                    Text("Founders")
                } footer: {
                    Text("Open reports about people and content. Handle them within 24 hours.")
                }
            }

            Section("Help and legal") {
                Link(destination: Legal.supportURL) {
                    Label("Help and support", systemImage: "questionmark.circle")
                }
                Link(destination: Legal.privacyURL) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
                Link(destination: Legal.termsURL) {
                    Label("Terms of Use", systemImage: "doc.text")
                }
            }

            Section {
                signOutRow
            } footer: {
                Text("Your scans and crews stay safe. Sign back in any time.")
            }

            Section {
                NavigationLink {
                    DeleteAccountView(model: DeleteAccountModel(auth: environment.auth, store: environment.store))
                } label: {
                    Label("Delete account", systemImage: "trash")
                        .foregroundStyle(.ruby)
                }
            } footer: {
                Text("Removes your profile, scans and photos for good.")
            }

            #if DEBUG
            Section("Debug") {
                NavigationLink {
                    DebugSettingsView(model: DebugSettingsModel(health: environment.health, reminders: environment.reminders))
                } label: {
                    Label("Debug settings", systemImage: "ladybug")
                }
            }
            #endif
        }
        .labelStyle(SettingsLabelStyle())
        .foregroundStyle(.foam)
        .scrollContentBackground(.hidden)
        .background(Color.stout.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if model == nil { model = SettingsModel(session: session) }
        }
        .task {
            guard profile.isAdmin else { return }
            openReports = (try? await environment.moderation.openReportCount()) ?? 0
        }
    }

    /// Saves the leaderboard switch at once; flips back if it fails.
    private func setOnBoard(_ isOn: Bool) async {
        let previous = isOnBoard ?? profile.onGlobalLeaderboard
        isOnBoard = isOn
        boardError = nil
        do {
            let updated = try await environment.profiles.setOnGlobalLeaderboard(userId: profile.id, isOn)
            session.profileUpdated(updated)
        } catch {
            isOnBoard = previous
            boardError = error.errorDescription ?? "Couldn't save that. Try again."
        }
    }

    @ViewBuilder
    private var signOutRow: some View {
        if let model {
            @Bindable var model = model
            Button {
                model.isSignOutConfirmationPresented = true
            } label: {
                HStack {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    Spacer()
                    if model.isSigningOut { ProgressView().tint(.foamMuted) }
                }
            }
            .disabled(model.isSigningOut)
            .confirmationDialog("Sign out of Splitsy?", isPresented: $model.isSignOutConfirmationPresented, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await model.signOut() }
                }
            } message: {
                Text("Your scans and crews stay safe. Sign back in any time.")
            }
        }
    }
}

/// Edit profile: the profile setup screen in edit mode. Goes back to Settings after saving.
private struct EditProfileScreen: View {
    let profile: Profile

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProfileSetupView(model: ProfileSetupModel(editing: profile, profiles: environment.profiles)) { updated in
            session.profileUpdated(updated)
            dismiss()
        }
    }
}

/// Body-size row labels with a hierarchical icon, in the row's colour.
private struct SettingsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
                .textStyle(.body)
        } icon: {
            configuration.icon
                .symbolRenderingMode(.hierarchical)
        }
    }
}

#Preview {
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        SettingsView(profile: .sample)
    }
    .previewEnvironment(environment)
    .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
    .preferredColorScheme(.dark)
}
