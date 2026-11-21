import SwiftUI

/// Covers the whole app when this build is older than the minimum version (see `UpdateGate`). There's no close
/// button, swipe or "Later" on purpose (Wouter, 21 Nov 2026): the only way on is the App Store.
struct UpdateRequiredView: View {
    let current: AppVersion?
    let minimum: AppVersion?

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var markSize: CGFloat = 88

    var body: some View {
        ZStack {
            Color.stout.ignoresSafeArea()

            VStack(spacing: Spacing.l) {
                Spacer()

                Image("AppMark")
                    .resizable()
                    .frame(width: markSize, height: markSize)
                    .clipShape(RoundedRectangle(cornerRadius: markSize * 0.2237, style: .continuous))
                    .accessibilityHidden(true)

                VStack(spacing: Spacing.s) {
                    Text("Time to update")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("This version of Splitsy is no longer supported. Update to the latest version to keep playing with your crew.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)

                Spacer()

                VStack(spacing: Spacing.s) {
                    PrimaryButton("Update Splitsy", systemImage: "arrow.down.app") {
                        openURL(Legal.appStoreURL)
                    }
                    if let current, let minimum {
                        Text("You have version \(current.description). Version \(minimum.description) or newer is needed.")
                            .textStyle(.caption)
                            .foregroundStyle(.foamFaint)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.l)
        }
        .accessibilityAddTraits(.isModal)
    }
}

#Preview {
    UpdateRequiredView(current: AppVersion("1.1.1"), minimum: AppVersion("1.2.0"))
}
