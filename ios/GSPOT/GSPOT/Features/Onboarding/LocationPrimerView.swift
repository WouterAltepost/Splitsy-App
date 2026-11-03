import SwiftUI

@Observable @MainActor
final class LocationPrimerModel {
    private(set) var isRequesting = false
    private let location: any LocationService

    init(location: any LocationService) {
        self.location = location
    }

    /// The user already answered the system prompt once (on this install), so there's nothing to ask.
    var isAlreadyAnswered: Bool { location.permission != .notDetermined }

    func requestPermission() async {
        isRequesting = true
        defer { isRequesting = false }
        _ = await location.requestWhenInUsePermission()
    }
}

/// Explains why Splitsy wants location before iOS asks. When In Use only, never Always.
/// Saying no is fine: the flow carries on, and the map asks again in context later.
struct LocationPrimerView: View {
    let onContinue: () -> Void

    @State private var model: LocationPrimerModel
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    init(model: LocationPrimerModel, onContinue: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onContinue = onContinue
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Image(systemName: "location.circle")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foam)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Find stout near you")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Here's what Splitsy uses your location for:")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                VStack(alignment: .leading, spacing: Spacing.m) {
                    PrimerReason(systemImage: "map", title: "Bars around you", message: "See where your crew splits the G nearby.")
                    PrimerReason(systemImage: "mappin.and.ellipse", title: "Checking you're at the bar", message: "Scans at a bar count for your crew's leaderboard.")
                    PrimerReason(systemImage: "lock", title: "Only while you use the app", message: "Never in the background, never shared on a map.")
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xl)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xs) {
                if model.isAlreadyAnswered {
                    PrimaryButton("Continue", action: onContinue)
                } else {
                    PrimaryButton("Allow location", systemImage: "location.fill", isLoading: model.isRequesting) {
                        Task {
                            await model.requestPermission()
                            onContinue()
                        }
                    }
                    Button("Not now", action: onContinue)
                        .textStyle(.headline)
                        .foregroundStyle(.foamMuted)
                        .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
            .padding(.top, Spacing.s)
            // Opaque, so text scrolled under the button doesn't show through.
            .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

/// An icon, a title and one line of explanation. Used by the onboarding primers.
struct PrimerReason: View {
    let systemImage: String
    let title: String
    let message: String

    @ScaledMetric(relativeTo: .headline) private var iconWidth: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: systemImage)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foamMuted)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).textStyle(.headline).foregroundStyle(.foam)
                Text(message).textStyle(.callout).foregroundStyle(.foamMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        LocationPrimerView(model: LocationPrimerModel(location: MockLocationService())) {}
    }
    .preferredColorScheme(.dark)
}
