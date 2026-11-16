import SwiftUI

/// "By continuing you agree to the Terms of Use and Privacy Policy", with both as links.
/// Shown where an account is created (email, Sign in with Apple, profile setup).
struct TermsNotice: View {
    var lead = "By continuing you agree to the"

    var body: some View {
        Text(attributed)
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
            .tint(.foam)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var attributed: AttributedString {
        let markdown = "\(lead) [Terms of Use](\(Legal.termsURL.absoluteString)) and [Privacy Policy](\(Legal.privacyURL.absoluteString))."
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = .single
        }
        return text
    }
}

#Preview {
    TermsNotice()
        .padding()
        .background(Color.stout)
        .preferredColorScheme(.dark)
}
