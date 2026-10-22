import SwiftUI

/// The line under a `FormField`.
enum FieldStatus: Equatable {
    case none
    case help(String)
    case checking(String)
    case success(String)
    case error(String)
}

/// A labelled input on the raised surface, with one line of help or status below it.
/// The status line keeps its height, so the layout doesn't jump as messages come and go.
struct FormField<Input: View>: View {
    let label: String
    var status: FieldStatus = .none
    @ViewBuilder let input: Input

    init(_ label: String, status: FieldStatus = .none, @ViewBuilder input: () -> Input) {
        self.label = label
        self.status = status
        self.input = input()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(label)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .textCase(.uppercase)

            input
                .textStyle(.body)
                .foregroundStyle(.foam)
                .tint(.foam)
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: 52)
                .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                }

            statusLine
                .frame(minHeight: 18, alignment: .topLeading)
                .animation(Motion.quick, value: status)
        }
        .accessibilityElement(children: .contain)
    }

    private var borderColor: Color {
        if case .error = status { return Color.ruby.opacity(0.7) }
        return .hairline
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .none:
            Color.clear.frame(height: 0)
        case .help(let text):
            Text(text).textStyle(.callout).foregroundStyle(.foamMuted)
        case .checking(let text):
            HStack(spacing: Spacing.xs) {
                ProgressView().controlSize(.mini).tint(.foamMuted)
                Text(text).textStyle(.callout).foregroundStyle(.foamMuted)
            }
        case .success(let text):
            Label(text, systemImage: "checkmark.circle.fill")
                .textStyle(.callout)
                .foregroundStyle(.moss)
                .transition(.opacity)
        case .error(let text):
            Label(text, systemImage: "exclamationmark.circle.fill")
                .textStyle(.callout)
                .foregroundStyle(.ruby)
                .transition(.opacity)
        }
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        FormField("Email", status: .help("We'll send you a 6-digit code.")) {
            TextField("you@example.com", text: .constant(""))
        }
        FormField("Username", status: .checking("Checking…")) {
            TextField("username", text: .constant("wou"))
        }
        FormField("Username", status: .success("Available")) {
            TextField("username", text: .constant("wouter_a"))
        }
        FormField("Username", status: .error("That username is taken.")) {
            TextField("username", text: .constant("wouter"))
        }
    }
    .padding(Spacing.screen)
    .screenBackground()
}
