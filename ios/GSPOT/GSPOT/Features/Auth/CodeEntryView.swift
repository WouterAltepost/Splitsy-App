import SwiftUI

@Observable @MainActor
final class CodeEntryModel {
    static let codeLength = 6
    static let resendDelay: Duration = .seconds(30)

    let email: String
    private(set) var code = ""
    private(set) var isVerifying = false
    private(set) var errorMessage: String?
    /// Bumped on every wrong code, to shake the boxes.
    private(set) var failureCount = 0
    private(set) var resendAvailableAt: Date
    private(set) var isResending = false
    private(set) var didResend = false

    private let auth: any AuthService

    init(email: String, auth: any AuthService, now: Date = .now) {
        self.email = email
        self.auth = auth
        self.resendAvailableAt = now.addingTimeInterval(Self.resendDelay.timeInterval)
    }

    /// Keeps digits only, at most 6, and verifies as soon as all 6 are in (typed, pasted or autofilled).
    func updateCode(_ raw: String) {
        let digits = String(raw.filter(\.isASCIIDigit).prefix(Self.codeLength))
        guard digits != code, !isVerifying else { return }
        code = digits
        if !digits.isEmpty { errorMessage = nil }
        if digits.count == Self.codeLength {
            Task { await verify() }
        }
    }

    func verify() async {
        guard code.count == Self.codeLength, !isVerifying else { return }
        isVerifying = true
        defer { isVerifying = false }
        do {
            try await auth.verifyCode(code, email: email)
            // Signed in: SessionModel takes it from here.
        } catch {
            errorMessage = error.errorDescription
            failureCount += 1
            code = ""
        }
    }

    func resend(now: Date = .now) async {
        guard now >= resendAvailableAt, !isResending else { return }
        isResending = true
        defer { isResending = false }
        do {
            // A code already went to this email, so the account exists by now; resending can't create a stray one.
            try await auth.sendCode(to: email, createAccount: true)
            errorMessage = nil
            didResend = true
            resendAvailableAt = Date.now.addingTimeInterval(Self.resendDelay.timeInterval)
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

private extension Duration {
    var timeInterval: TimeInterval { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

/// Enter the 6-digit code from the email. Paste and autofill work; it submits by itself.
struct CodeEntryView: View {
    let onChangeEmail: () -> Void

    @State private var model: CodeEntryModel
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(model: CodeEntryModel, onChangeEmail: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onChangeEmail = onChangeEmail
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Check your email")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Enter the 6-digit code we sent to **\(model.email)**.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    OneTimeCodeField(
                        code: Binding(get: { model.code }, set: { model.updateCode($0) }),
                        length: CodeEntryModel.codeLength,
                        isError: model.errorMessage != nil,
                        shakeTrigger: model.failureCount,
                        isFocused: $isFocused
                    )
                    .disabled(model.isVerifying)
                    .opacity(model.isVerifying ? 0.6 : 1)

                    status
                        .frame(minHeight: 22, alignment: .leading)
                }

                resendRow
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Change email", action: onChangeEmail)
            }
        }
        .onAppear { isFocused = true }
        .animation(Motion.quick, value: model.errorMessage)
        .animation(Motion.quick, value: model.isVerifying)
        // Wrong code and failed resend alike: every new error message gets one error haptic.
        .sensoryFeedback(Haptics.error, trigger: model.errorMessage) { _, new in new != nil }
    }

    @ViewBuilder
    private var status: some View {
        if model.isVerifying {
            HStack(spacing: Spacing.xs) {
                ProgressView().controlSize(.small).tint(.foamMuted)
                Text("Checking code…").textStyle(.callout).foregroundStyle(.foamMuted)
            }
        } else if let errorMessage = model.errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                .textStyle(.callout)
                .foregroundStyle(.ruby)
        } else if model.didResend {
            Label("New code sent.", systemImage: "checkmark.circle.fill")
                .textStyle(.callout)
                .foregroundStyle(.moss)
        }
    }

    private var resendRow: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = Int(model.resendAvailableAt.timeIntervalSince(context.date).rounded(.up))
            resendLayout {
                Text("No code?")
                    .foregroundStyle(.foamMuted)
                if remaining > 0 {
                    Text("Resend in \(CountdownText.format(seconds: remaining))")
                        .monospacedDigit()
                        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                        .foregroundStyle(.foamMuted)
                        .animation(Motion.quick, value: remaining)
                } else if model.isResending {
                    ProgressView().controlSize(.small).tint(.foam)
                } else {
                    Button("Resend code") {
                        Task { await model.resend() }
                    }
                    .foregroundStyle(.foam)
                    .fontWeight(.semibold)
                }
            }
            .textStyle(.callout)
            .frame(minHeight: Spacing.minTouchTarget)
        }
    }

    /// Side by side, stacked at accessibility text sizes.
    private var resendLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.xs))
    }
}

#Preview {
    NavigationStack {
        CodeEntryView(model: CodeEntryModel(email: "wouter@example.com", auth: MockAuthService())) {}
    }
    .preferredColorScheme(.dark)
}
