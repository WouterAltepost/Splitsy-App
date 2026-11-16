import Foundation
import Observation

/// Decides which part of the app is on screen, from the auth session and the user's profile.
///
///     launching → signedOut → needsProfile → settingUp → ready
///
/// The launch screen stays up until the SDK has restored (or not) the stored session,
/// so the wrong screen never flashes.
@Observable @MainActor
final class SessionModel {
    enum Phase: Equatable {
        /// Restoring the stored session, or loading the profile after sign-in.
        case launching
        /// Signed in, but the profile couldn't be loaded and nothing is cached.
        case launchFailed(String)
        /// Welcome, age gate, email and code.
        case signedOut
        /// Signed in without a profile row yet.
        case needsProfile(AuthSession)
        /// Profile just created: location primer and invite step still to go.
        case settingUp(Profile)
        case ready(Profile)
    }

    private(set) var phase: Phase = .launching
    /// True from "Sign out" until the log in screen is ready under the sign-out curtain (`SignOutCurtain`).
    private(set) var isSigningOut = false
    /// An invite code from a link that hasn't been joined or dismissed yet. Survives relaunches and onboarding.
    private(set) var pendingInviteCode: String?
    var isInviteSheetPresented = false

    private let auth: any AuthService
    private let profiles: any ProfileService
    private let store: LocalStore
    /// Cleared on sign out, so the next account on this phone doesn't get someone else's reminders.
    private let reminders: EventReminders?
    private var session: AuthSession?
    private var profileTask: Task<Void, Never>?

    init(auth: any AuthService, profiles: any ProfileService, store: LocalStore, reminders: EventReminders? = nil) {
        self.auth = auth
        self.profiles = profiles
        self.store = store
        self.reminders = reminders
        self.pendingInviteCode = store.pendingInviteCode
    }

    var profile: Profile? {
        switch phase {
        case .settingUp(let profile), .ready(let profile): profile
        default: nil
        }
    }

    /// Follows session changes for as long as the calling task lives. Call from the root `.task`.
    func run() async {
        for await session in auth.sessionChanges() {
            handle(session)
        }
    }

    func retry() {
        guard let session else { return }
        loadProfile(for: session)
    }

    // MARK: Profile setup

    func profileCreated(_ profile: Profile) {
        store.cachedProfile = profile
        phase = .settingUp(profile)
    }

    func finishSetup() {
        guard case .settingUp(let profile) = phase else { return }
        // The invite step joins or clears a code it was given; a link that arrived after it still gets the sheet.
        enterApp(with: profile)
    }

    func profileUpdated(_ profile: Profile) {
        store.cachedProfile = profile
        switch phase {
        case .settingUp: phase = .settingUp(profile)
        case .ready: phase = .ready(profile)
        default: break
        }
    }

    /// Covers the app with the sign-out curtain, signs out once it's covered, then lifts it off the log in screen.
    func signOut() async {
        guard !isSigningOut else { return }
        isSigningOut = true
        try? await Task.sleep(for: SignOutCurtain.riseDuration)
        await auth.signOut()
        // Long enough to read "Cheers" while the log in screen settles in underneath.
        try? await Task.sleep(for: .milliseconds(1_100))
        isSigningOut = false
    }

    // MARK: Invites

    /// Handles `splitsy://join/<code>`. Before onboarding is done the code waits; afterwards the join sheet opens.
    func open(_ url: URL) {
        guard case .join(let code) = DeepLink(url: url) else { return }
        savePendingInvite(code)
        if case .ready = phase {
            isInviteSheetPresented = true
        }
    }

    func savePendingInvite(_ code: String?) {
        pendingInviteCode = code
        store.pendingInviteCode = code
    }

    // MARK: Session handling

    private func handle(_ newSession: AuthSession?) {
        guard let newSession else {
            let wasSignedIn = session != nil
            session = nil
            profileTask?.cancel()
            if wasSignedIn {
                store.clearAccountData()
                pendingInviteCode = nil
                Task { [reminders] in await reminders?.clearAll() }
                // Crew photos belong to this account's crews; the next account on this phone starts empty.
                ScanPhotoCache.shared.removeAll()
                ScanPhotoCache.photos.removeAll()
            }
            isInviteSheetPresented = false
            phase = .signedOut
            return
        }

        // A token refresh for the same user changes nothing on screen (unless the last load failed: then it retries).
        if newSession.userId == session?.userId, !isLaunchFailed { return }
        session = newSession
        // An Apple private relay address can't receive our codes; those accounts log in with Apple again.
        if let email = newSession.email, !email.lowercased().hasSuffix("privaterelay.appleid.com") {
            store.lastSignInEmail = email
        }
        loadProfile(for: newSession)
    }

    private var isLaunchFailed: Bool {
        if case .launchFailed = phase { true } else { false }
    }

    private func loadProfile(for session: AuthSession) {
        profileTask?.cancel()

        // A returning user goes straight in with the cached profile; the fetch below refreshes it quietly.
        let cached = store.cachedProfile.flatMap { $0.id == session.userId ? $0 : nil }
        if let cached {
            enterApp(with: cached)
        } else {
            store.cachedProfile = nil
            phase = .launching
        }

        profileTask = Task {
            do {
                let profile = try await profiles.fetchProfile(id: session.userId)
                guard !Task.isCancelled, self.session?.userId == session.userId else { return }
                if let profile {
                    store.cachedProfile = profile
                    if case .settingUp = phase {
                        phase = .settingUp(profile)
                    } else {
                        enterApp(with: profile)
                    }
                } else {
                    store.cachedProfile = nil
                    phase = .needsProfile(session)
                }
            } catch {
                guard !Task.isCancelled, self.session?.userId == session.userId else { return }
                // With a cached profile the user is already in; stay there and try again next launch.
                if cached == nil {
                    phase = .launchFailed(error.localizedDescription)
                }
            }
        }
    }

    /// A code still waiting here (a link opened before onboarding finished, or saved by an older build) gets the join sheet.
    private func enterApp(with profile: Profile) {
        phase = .ready(profile)
        if pendingInviteCode != nil {
            isInviteSheetPresented = true
        }
    }
}
