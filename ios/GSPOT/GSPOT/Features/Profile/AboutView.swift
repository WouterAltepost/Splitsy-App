import SwiftUI

/// Settings > About: what Splitsy is, the house rules and "Enjoy responsibly" (SPEC 4.7).
struct AboutView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var markSize: CGFloat = 72

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Image("AppMark")
                        .resizable()
                        .frame(width: markSize, height: markSize)
                        .clipShape(RoundedRectangle(cornerRadius: markSize * 0.2237, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Splitsy")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Split the G with your crew. Photograph your pint after the first sip, and Splitsy measures how close the line sits to the middle of the G.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                section("Enjoy responsibly", systemImage: "heart") {
                    bullet("Splitsy is for adults of legal drinking age, 18 and over.")
                    bullet("Each split scores on how close the line sits to the middle of the G. There's no prize for speed, so take your time over every pint.")
                    bullet("Take your time, drink water in between, and look out for each other.")
                    bullet("Never drink and drive. Plan your way home before you head out.")
                }

                section("House rules", systemImage: "list.bullet") {
                    bullet("One scan per pint.")
                    bullet("Scan after the first sip, with the whole glass in frame.")
                    bullet("Your crew sees every scan photo. Keep it honest.")
                }

                section("Credits", systemImage: "info.circle") {
                    bullet("Bar data © OpenStreetMap contributors.")
                    bullet("Splitsy isn't affiliated with or endorsed by any brewery.")
                }

                Text(versionText)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.l)
        }
        .screenBackground()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }

    private func section<Content: View>(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label(title, systemImage: systemImage)
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text("•")
                .foregroundStyle(.foamMuted)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(.foam)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textStyle(.callout)
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .preferredColorScheme(.dark)
}
