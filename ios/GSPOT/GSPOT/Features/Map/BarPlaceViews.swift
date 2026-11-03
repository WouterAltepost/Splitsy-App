import MapKit
import SwiftUI

/// The bar's front from Apple's street-level imagery (Look Around): swipe to look around, tap for full screen.
/// Below it, a way into Apple Maps' own place card, which has the venue's photos, hours and reviews.
/// Both are free and need no API key. Without imagery the card shows just the place-card button, or nothing.
struct BarPhotoCard: View {
    let state: BarDetailModel.PhotoState
    let hasPlace: Bool
    let onShowPlace: () -> Void

    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 180

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            switch state {
            case .loading:
                SkeletonBlock(height: height, cornerRadius: Radius.card)
                    .accessibilityLabel("Loading a photo of the bar")
            case .none:
                EmptyView()
            case .loaded(let scene):
                LookAroundPreview(
                    initialScene: scene,
                    allowsNavigation: true,
                    showsRoadLabels: false,
                    pointsOfInterest: .excludingAll,
                    badgePosition: .bottomTrailing
                )
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .accessibilityLabel("Street view of the bar. Double-tap to look around.")
            }
            if hasPlace {
                Button(action: onShowPlace) {
                    Label("Photos and details in Apple Maps", systemImage: "photo.on.rectangle")
                        .textStyle(.callout)
                        .foregroundStyle(.foam)
                        .frame(minHeight: Spacing.minTouchTarget)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Terrace and football: what's known, and a way for anyone to answer or correct it. The map filters on these.
struct BarFeaturesCard: View {
    let bar: Bar
    /// The feature being saved, for a spinner on its row.
    let saving: BarFeature?
    let onSet: (BarFeature, Bool?) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                ForEach(BarFeature.allCases, id: \.self) { feature in
                    row(feature)
                }
                if BarFeature.allCases.contains(where: { bar.value(of: $0) == nil }) {
                    Text("Been here? Your answer helps everyone filter the map.")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }
            }
        }
    }

    private func row(_ feature: BarFeature) -> some View {
        let value = bar.value(of: feature)
        return HStack(spacing: Spacing.s) {
            Label(feature.question, systemImage: feature.systemImage)
                .textStyle(.body)
                .foregroundStyle(.foam)
                .symbolRenderingMode(.hierarchical)
            Spacer(minLength: Spacing.xs)
            if saving == feature {
                ProgressView().tint(.foamMuted)
            }
            Menu {
                Button("Yes", systemImage: "checkmark") { onSet(feature, true) }
                Button("No", systemImage: "xmark") { onSet(feature, false) }
                Button("Not sure", systemImage: "questionmark") { onSet(feature, nil) }
            } label: {
                HStack(spacing: Spacing.xxs) {
                    Text(Self.answer(value))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .textStyle(.headline)
                .foregroundStyle(value == nil ? Color.foamMuted : Color.foam)
                .frame(minHeight: Spacing.minTouchTarget)
                .contentShape(Rectangle())
            }
            .disabled(saving != nil)
            .accessibilityLabel("\(feature.question) \(Self.answer(value))")
            .accessibilityHint("Change the answer")
        }
    }

    static func answer(_ value: Bool?) -> String {
        switch value {
        case true?: "Yes"
        case false?: "No"
        case nil: "Not sure"
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.m) {
            BarPhotoCard(state: .loading, hasPlace: true) {}
            BarFeaturesCard(bar: Bar.samples[0], saving: nil) { _, _ in }
            BarFeaturesCard(bar: Bar.samples[1], saving: .football) { _, _ in }
        }
        .padding(Spacing.screen)
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}

/// The bar's crown: the best split ever scored here. Named for you and crew mates; otherwise just the score to beat.
struct BarCrownCard: View {
    let state: BarDetailModel.CrownState

    var body: some View {
        switch state {
        case .loading:
            SkeletonBlock(height: 64, cornerRadius: Radius.card)
        case .failed:
            EmptyView()
        case .none:
            row(
                tint: .foamFaint,
                title: "No crown yet",
                detail: "The first scored split here takes it."
            )
        case .loaded(let crown):
            if crown.isMe {
                row(tint: .gold, title: "You hold the crown · \(crown.score)", detail: "Your split is the best ever scored here.")
            } else if let name = crown.displayName {
                row(
                    tint: crown.avatarColor?.color ?? .foam,
                    title: "\(CompetitionCopy.firstName(name)) holds the crown · \(crown.score)",
                    detail: crown.score == 100 ? "A perfect 100. It can only be matched, not beaten." : "Beat \(crown.score) here to take it."
                )
            } else {
                row(
                    tint: .foamMuted,
                    title: "Crown: \(crown.score) to beat",
                    detail: crown.score == 100 ? "Held with a perfect 100." : "Held by a player outside your crews. Beat it to take it."
                )
            }
        }
    }

    private func row(tint: Color, title: String, detail: String) -> some View {
        Card {
            HStack(spacing: Spacing.s) {
                Image(systemName: "crown.fill")
                    .font(.title3)
                    .foregroundStyle(.stout)
                    .frame(width: 40, height: 40)
                    .background(tint, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text(detail)
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
