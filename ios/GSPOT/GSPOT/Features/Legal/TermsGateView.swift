import SwiftUI

@Observable @MainActor
final class TermsGateModel {
    private(set) var isAccepting = false
    private(set) var errorMessage: String?

    private let profiles: any ProfileService

    init(profiles: any ProfileService) {
        self.profiles = profiles
    }

    /// Returns the profile with the accepted version, or nil (the error shows). `current` is the profile on screen
    /// now: the screen can open on the cached profile from an older build and get the fresh one a moment later,
    /// so the profile is reloaded after accepting rather than kept from when the screen opened.
    func accept(current: Profile) async -> Profile? {
        isAccepting = true
        errorMessage = nil
        defer { isAccepting = false }
        do throws(ProfileServiceError) {
            try await profiles.acceptTerms(version: Legal.termsVersion)
        } catch {
            errorMessage = error.errorDescription
            return nil
        }
        if let fresh = try? await profiles.fetchProfile(id: current.id), !fresh.needsTerms {
            return fresh
        }
        var accepted = current
        accepted.termsVersion = Legal.termsVersion
        return accepted
    }
}

/// Shown once to accounts that haven't accepted the current terms of use (everyone who signed up before
/// phase 09, and everyone again when `Legal.termsVersion` goes up).
struct TermsGateView: View {
    let profile: Profile

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var model: TermsGateModel?
    @ScaledMetric(relativeTo: .largeTitle) private var markSize: CGFloat = 72

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Image("AppMark")
                    .resizable()
                    .frame(width: markSize, height: markSize)
                    .clipShape(RoundedRectangle(cornerRadius: markSize * 0.2237, style: .continuous))
                    .accessibilityHidden(true)
                    .padding(.top, Spacing.xl)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Our terms of use")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Splitsy now has terms of use and a privacy policy. Please read them and agree to keep playing.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                Card {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        point("person.badge.shield.checkmark", "Splitsy is for adults of legal drinking age, 18 and over.")
                        point("hand.raised", "No offensive, hateful or sexual content, and no harassment. It's removed, and accounts that break the rules are suspended.")
                        point("flag", "See something that crosses the line? Report it from its ⋯ menu, or block the person. A founder looks at every report within 24 hours.")
                        point("lock", "Your photos are seen only by your crews and the people you let follow you.")
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Link(destination: Legal.termsURL) {
                        Label("Read the Terms of Use", systemImage: "doc.text")
                    }
                    Link(destination: Legal.privacyURL) {
                        Label("Read the Privacy Policy", systemImage: "hand.raised.square")
                    }
                }
                .textStyle(.callout)
                .foregroundStyle(.foam)

                if let message = model?.errorMessage {
                    ErrorBanner(message: message) { accept() }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xs) {
                PrimaryButton("I agree", isLoading: model?.isAccepting ?? false, action: accept)
                Button("Sign out") { Task { await session.signOut() } }
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .frame(minHeight: Spacing.minTouchTarget)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.s)
            .background(Color.stout)
        }
        .screenBackground()
        .onAppear {
            if model == nil { model = TermsGateModel(profiles: environment.profiles) }
        }
    }

    private func point(_ systemImage: String, _ text: String) -> some View {
        Label {
            Text(text)
                .foregroundStyle(.foam)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.gold)
        }
        .textStyle(.callout)
    }

    private func accept() {
        Task {
            if let accepted = await model?.accept(current: profile) {
                session.profileUpdated(accepted)
            }
        }
    }
}

/// A founder suspended this account (`profiles.banned_at`), for good or until `until` (phase 10: timed suspensions
/// of 1, 7 or 30 days that lift themselves).
struct SuspendedView: View {
    /// The end of a timed suspension; `nil`: a permanent ban.
    var until: Date?

    @Environment(SessionModel.self) private var session
    @Environment(\.openURL) private var openURL

    private var title: String {
        guard let until else { return "Your account is suspended" }
        return "Suspended until \(until.formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
    }

    private var message: String {
        if until != nil {
            return "A founder suspended this account for breaking the Splitsy terms of use. It opens again by itself then: sign in and carry on. Think this is a mistake? Email \(Legal.supportEmail)."
        }
        return "A founder suspended this account for breaking the Splitsy terms of use. Think this is a mistake? Email \(Legal.supportEmail)."
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            Spacer()
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 48))
                .foregroundStyle(.foamMuted)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.xs) {
                Text(title)
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                    .multilineTextAlignment(.center)
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(spacing: Spacing.xs) {
                SecondaryButton("Email support", systemImage: "envelope") {
                    if let mail = URL(string: "mailto:\(Legal.supportEmail)?subject=Splitsy%20account") { openURL(mail) }
                }
                Button("Sign out") { Task { await session.signOut() } }
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .frame(minHeight: Spacing.minTouchTarget)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.m)
        .screenBackground()
    }
}

#Preview("Terms") {
    let environment = AppEnvironment.mockSignedIn()
    TermsGateView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}

#Preview("Suspended") {
    let environment = AppEnvironment.mockSignedIn()
    SuspendedView(until: .now.addingTimeInterval(7 * 86_400))
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}
