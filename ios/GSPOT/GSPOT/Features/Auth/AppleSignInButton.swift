import AuthenticationServices
import CryptoKit
import SwiftUI

/// The native "Continue with Apple" button (Sign in with Apple, guideline 4.8). Signs in through Supabase with
/// Apple's identity token and a hashed nonce; `SessionModel` moves the app on from there. A new account goes
/// through the age gate (if not passed on this phone) and profile setup like an email account.
struct AppleSignInButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var rawNonce = ""
    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: Spacing.xs) {
            SignInWithAppleButton(.continue) { request in
                rawNonce = AppleNonce.random()
                request.requestedScopes = [.fullName, .email]
                request.nonce = AppleNonce.sha256(rawNonce)
            } onCompletion: { result in
                handle(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 52)
            .clipShape(Capsule())
            .disabled(isSigningIn)
            .overlay {
                if isSigningIn {
                    Capsule().fill(Color.white)
                    ProgressView().tint(.black)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .textStyle(.caption)
                    .foregroundStyle(.ruby)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sensoryFeedback(Haptics.error, trigger: errorMessage) { _, new in new != nil }
    }

    private func handle(_ result: Result<ASAuthorization, any Error>) {
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = AuthServiceError.appleFailed.errorDescription
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = AuthServiceError.appleFailed.errorDescription
                return
            }
            let code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
            // Apple sends the name only the first time; keep it for the profile setup screen.
            if let name = credential.fullName {
                let formatted = PersonNameComponentsFormatter.localizedString(from: name, style: .default)
                if !formatted.isEmpty { environment.store.appleDisplayName = formatted }
            }
            let nonce = rawNonce
            Task {
                isSigningIn = true
                defer { isSigningIn = false }
                do throws(AuthServiceError) {
                    try await environment.auth.signInWithApple(idToken: idToken, nonce: nonce, authorizationCode: code)
                } catch {
                    errorMessage = error.errorDescription
                }
            }
        }
    }
}

/// The nonce Supabase checks against Apple's identity token: Apple gets its SHA-256, Supabase the raw value.
nonisolated enum AppleNonce {
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

#Preview {
    AppleSignInButton()
        .padding()
        .previewEnvironment()
        .background(Color.stout)
        .preferredColorScheme(.dark)
}
