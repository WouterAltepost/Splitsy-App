import Foundation
import Supabase

/// The signed-in user, as the app sees it. Keeps Supabase types out of features.
nonisolated struct AuthSession: Equatable, Sendable {
    let userId: UUID
    let email: String?
}

nonisolated enum AuthServiceError: LocalizedError, Equatable {
    case invalidEmail
    /// Supabase answers a wrong code and an expired code with the same error, so they share a case.
    case wrongOrExpiredCode
    case rateLimited
    case invalidCredentials
    /// Logging in (not signing up) with an email that has no account.
    case noAccount
    /// Supabase's built-in mailer only delivers to the project's team members until custom SMTP is set up.
    case emailNotAllowed
    case network
    /// `delete-account` failed; nothing was signed out. Safe to try again.
    case deleteFailed
    /// A founder suspended the account (Auth answers `user_banned`).
    case suspended
    /// Sign in with Apple didn't go through (not a cancel).
    case appleFailed
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .deleteFailed: "Couldn't delete your account. Try again in a moment."
        case .suspended: "This account is suspended for breaking the Splitsy terms of use."
        case .appleFailed: "Sign in with Apple didn't work. Try again, or use your email."
        case .invalidEmail: "That email address doesn't look right."
        case .wrongOrExpiredCode: "That code is wrong or has expired."
        case .rateLimited: "Too many tries. Wait a minute, then try again."
        case .invalidCredentials: "Wrong email or password."
        case .noAccount: "There's no Splitsy account with this email. Check it, or create a new account below."
        case .emailNotAllowed: "We can't send a code to this address yet. Try another email."
        case .network: "You're offline. Check your connection and try again."
        case .unknown(let message): message
        }
    }
}

/// Email OTP sign-in, the current session, session changes and account deletion.
protocol AuthService: AnyObject {
    /// Emails a 6-digit code. With `createAccount` a new email gets an account (sign up); without it a new
    /// email fails with `.noAccount` (log in).
    func sendCode(to email: String, createAccount: Bool) async throws(AuthServiceError)
    /// Exchanges the emailed code for a session.
    func verifyCode(_ code: String, email: String) async throws(AuthServiceError)
    /// Signs in (or up) with Apple's identity token. `authorizationCode` goes to `apple-token`, so deleting the
    /// account can revoke the Apple sign-in later.
    func signInWithApple(idToken: String, nonce: String, authorizationCode: String?) async throws(AuthServiceError)
    /// The stored session, if any. It may be expired; the SDK refreshes it on the next request.
    func currentSession() -> AuthSession?
    /// Emits the stored session (or `nil`) first, then every change: sign in, sign out, refresh.
    func sessionChanges() -> AsyncStream<AuthSession?>
    func signOut() async
    /// Deletes the account and everything in it (`delete-account`), then signs this device out.
    func deleteAccount() async throws(AuthServiceError)

    #if DEBUG
    /// DEBUG builds only: for test accounts created in the Supabase dashboard.
    func signInWithPassword(email: String, password: String) async throws(AuthServiceError)
    #endif
}

final class LiveAuthService: AuthService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func sendCode(to email: String, createAccount: Bool) async throws(AuthServiceError) {
        do {
            try await client.auth.signInWithOTP(email: email, shouldCreateUser: createAccount)
        } catch {
            // Supabase answers a log in for an unknown email with "Signups not allowed for otp".
            if !createAccount, let code = (error as? AuthError)?.errorCode.rawValue,
               ["otp_disabled", "signup_disabled", "user_not_found"].contains(code) {
                throw .noAccount
            }
            throw Self.map(error, validationFailure: .invalidEmail)
        }
    }

    func verifyCode(_ code: String, email: String) async throws(AuthServiceError) {
        do {
            _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
        } catch {
            throw Self.map(error, validationFailure: .wrongOrExpiredCode)
        }
    }

    func signInWithApple(idToken: String, nonce: String, authorizationCode: String?) async throws(AuthServiceError) {
        do {
            _ = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
                provider: .apple, idToken: idToken, nonce: nonce
            ))
        } catch {
            throw Self.map(error, validationFailure: .appleFailed)
        }
        // Best effort: without the stored token, deleting the account still works, only the revoke is skipped.
        guard let authorizationCode else { return }
        let body = AppleTokenBody(authorizationCode: authorizationCode, clientId: Bundle.main.bundleIdentifier ?? "")
        try? await client.functions.invoke("apple-token", options: FunctionInvokeOptions(method: .post, body: body))
    }

    private nonisolated struct AppleTokenBody: Encodable, Sendable {
        let authorizationCode: String
        let clientId: String

        enum CodingKeys: String, CodingKey {
            case authorizationCode = "authorization_code"
            case clientId = "client_id"
        }
    }

    func currentSession() -> AuthSession? {
        client.auth.currentSession.map(Self.makeSession)
    }

    func sessionChanges() -> AsyncStream<AuthSession?> {
        let changes = client.auth.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await (event, session) in changes {
                    switch event {
                    case .initialSession, .signedIn, .signedOut, .tokenRefreshed, .userUpdated, .userDeleted:
                        continuation.yield(session.map(Self.makeSession))
                    case .passwordRecovery, .mfaChallengeVerified:
                        continue
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func signOut() async {
        // Local scope: signs this device out even when offline. Other devices stay signed in.
        try? await client.auth.signOut(scope: .local)
    }

    func deleteAccount() async throws(AuthServiceError) {
        do {
            try await client.functions.invoke("delete-account", options: FunctionInvokeOptions(method: .post))
        } catch is URLError {
            throw .network
        } catch {
            throw .deleteFailed
        }
        // The auth user is gone, so only the local session is left to clear.
        await signOut()
    }

    #if DEBUG
    func signInWithPassword(email: String, password: String) async throws(AuthServiceError) {
        do {
            _ = try await client.auth.signIn(email: email, password: password)
        } catch {
            throw Self.map(error, validationFailure: .invalidCredentials)
        }
    }
    #endif

    private nonisolated static func makeSession(_ session: Session) -> AuthSession {
        AuthSession(userId: session.user.id, email: session.user.email)
    }

    /// `validationFailure` is what a `validation_failed` answer means for the call that got it.
    private static func map(_ error: any Error, validationFailure: AuthServiceError) -> AuthServiceError {
        if error is URLError { return .network }
        guard let authError = error as? AuthError else { return .unknown(error.localizedDescription) }
        switch authError.errorCode {
        case .otpExpired: return .wrongOrExpiredCode
        case .overEmailSendRateLimit, .overRequestRateLimit: return .rateLimited
        case .invalidCredentials: return .invalidCredentials
        case .emailAddressNotAuthorized: return .emailNotAllowed
        case .userBanned: return .suspended
        case .validationFailed: return validationFailure
        case let code where code.rawValue == "email_address_invalid": return .invalidEmail
        default: return .unknown(authError.message)
        }
    }
}

/// For previews and tests. The code `123456` and the password `password` succeed; anything else fails.
final class MockAuthService: AuthService {
    static let validCode = "123456"

    private var session: AuthSession?
    private var continuations: [UUID: AsyncStream<AuthSession?>.Continuation] = [:]
    var latency: Duration

    init(session: AuthSession? = nil, latency: Duration = .milliseconds(600)) {
        self.session = session
        self.latency = latency
    }

    /// Logging in with an email that starts with "new" fails with `.noAccount`, to preview that state.
    func sendCode(to email: String, createAccount: Bool) async throws(AuthServiceError) {
        try? await Task.sleep(for: latency)
        guard Validation.isValidEmail(email) else { throw .invalidEmail }
        if !createAccount, email.hasPrefix("new") { throw .noAccount }
    }

    func verifyCode(_ code: String, email: String) async throws(AuthServiceError) {
        try? await Task.sleep(for: latency)
        guard code == Self.validCode else { throw .wrongOrExpiredCode }
        setSession(AuthSession(userId: Profile.sample.id, email: email))
    }

    func signInWithApple(idToken: String, nonce: String, authorizationCode: String?) async throws(AuthServiceError) {
        try? await Task.sleep(for: latency)
        setSession(AuthSession(userId: Profile.sample.id, email: "relay@privaterelay.appleid.com"))
    }

    func currentSession() -> AuthSession? { session }

    func sessionChanges() -> AsyncStream<AuthSession?> {
        let id = UUID()
        return AsyncStream { continuation in
            continuation.yield(session)
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.continuations[id] = nil }
            }
        }
    }

    func signOut() async {
        setSession(nil)
    }

    func deleteAccount() async throws(AuthServiceError) {
        try? await Task.sleep(for: latency)
        setSession(nil)
    }

    #if DEBUG
    func signInWithPassword(email: String, password: String) async throws(AuthServiceError) {
        try? await Task.sleep(for: latency)
        guard password == "password" else { throw .invalidCredentials }
        setSession(AuthSession(userId: Profile.sample.id, email: email))
    }
    #endif

    private func setSession(_ newSession: AuthSession?) {
        session = newSession
        for continuation in continuations.values { continuation.yield(newSession) }
    }
}
