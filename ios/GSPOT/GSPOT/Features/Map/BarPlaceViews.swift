import MapKit
import SwiftUI

/// A swipeable gallery of the bar: Apple's street view of the front first (swipe the view itself to look around),
/// then Google's photos, which usually show the inside too. Each Google photo loads only once its page is in view,
/// because every one can be a paid call. Below it, a way into Apple Maps' own place card.
struct BarPhotoCard: View {
    let state: BarDetailModel.PhotoState
    let googlePhotos: [BarPhoto]
    let isLoadingGoogle: Bool
    let hasPlace: Bool
    let loadImage: (BarPhoto) async -> UIImage?
    let onShowPlace: () -> Void

    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 200
    @State private var page: String?

    private enum Page: Identifiable {
        case street(MKLookAroundScene)
        case google(BarPhoto)

        var id: String {
            switch self {
            case .street: "street"
            case .google(let photo): photo.name
            }
        }
    }

    private var pages: [Page] {
        var pages: [Page] = []
        if case .loaded(let scene) = state { pages.append(.street(scene)) }
        pages += googlePhotos.map(Page.google)
        return pages
    }

    private var isLoading: Bool {
        pages.isEmpty && (state == .loading || isLoadingGoogle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if isLoading {
                SkeletonBlock(height: height, cornerRadius: Radius.card)
                    .accessibilityLabel("Loading photos of the bar")
            } else if !pages.isEmpty {
                gallery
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

    private var gallery: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Spacing.xs) {
                ForEach(pages) { page in
                    pageView(page)
                        .containerRelativeFrame(.horizontal)
                        .frame(height: height)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $page)
        .overlay(alignment: .bottom) {
            if pages.count > 1 { dots }
        }
        .sensoryFeedback(Haptics.selection, trigger: page)
    }

    @ViewBuilder
    private func pageView(_ page: Page) -> some View {
        switch page {
        case .street(let scene):
            LookAroundPreview(
                initialScene: scene,
                allowsNavigation: false,
                showsRoadLabels: false,
                pointsOfInterest: .excludingAll,
                badgePosition: .topTrailing
            )
            .accessibilityLabel("Street view of the front of the bar. Double-tap to look around.")
        case .google(let photo):
            GooglePhotoPage(photo: photo, load: loadImage)
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(pages) { item in
                Circle()
                    .fill(item.id == (page ?? pages.first?.id) ? Color.foam : Color.foam.opacity(0.4))
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, 5)
        .background(.black.opacity(0.35), in: Capsule())
        .padding(.bottom, Spacing.xs)
        .accessibilityHidden(true)
        .animation(Motion.quick, value: page)
    }
}

/// One Google photo, fetched when the page appears, with the credit Google requires.
private struct GooglePhotoPage: View {
    let photo: BarPhoto
    let load: (BarPhoto) async -> UIImage?

    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Color.surfaceRaised
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else if failed {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundStyle(.foamFaint)
                } else {
                    ProgressView().tint(.foamMuted)
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) { credit }
            .task {
                guard image == nil else { return }
                let loaded = await load(photo)
                withAnimation(Motion.quick) {
                    image = loaded
                    failed = loaded == nil
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                photo.isSplitsyPhoto
                    ? "Photo of the bar"
                    : photo.author.map { "Photo of the bar by \($0), from Google Maps" } ?? "Photo of the bar, from Google Maps"
            )
    }

    /// "Google Maps · Author"; the author links to their profile, as Google asks. Splitsy's own photos say "Splitsy".
    private var credit: some View {
        Button {
            if let uri = photo.authorURI { openURL(uri) }
        } label: {
            Text(photo.isSplitsyPhoto ? "Splitsy" : photo.author.map { "Google Maps · \($0)" } ?? "Google Maps")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.45), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(photo.authorURI == nil)
        .padding(Spacing.xs)
    }
}

/// Terrace, football, food and live music: what's known, and a way for anyone to answer or correct it. The map filters on these.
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
            BarPhotoCard(
                state: .none, googlePhotos: BarPhoto.samples, isLoadingGoogle: false, hasPlace: true,
                loadImage: { MockPhotoService.placeholder(seed: $0.name, wide: true) }, onShowPlace: {}
            )
            BarFeaturesCard(bar: Bar.samples[0], saving: nil) { _, _ in }
            BarFeaturesCard(bar: Bar.samples[1], saving: .football) { _, _ in }
        }
        .padding(Spacing.screen)
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}

/// The bar's crown within your crews (15 Nov 2026): the best split here by you or a crew mate. Strangers' splits
/// don't count. Yours when you hold it in any of your crews, otherwise the best crew mate's.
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
                title: "No crown in your crews yet",
                detail: "The best split here among you and your crew mates takes it."
            )
        case .loaded(let crown):
            if crown.isMe {
                row(tint: .gold, title: "You hold the crown · \(crown.score)", detail: "Your split is the best in your crew here.")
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
                    detail: crown.score == 100 ? "Held with a perfect 100." : "Held in one of your crews. Beat it to take it."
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
