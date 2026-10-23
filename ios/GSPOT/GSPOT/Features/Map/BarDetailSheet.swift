import MapKit
import SwiftUI

@Observable @MainActor
final class BarDetailModel {
    enum HighlightsState: Equatable {
        case loading
        case loaded([CrewHighlight])
        case failed(String)
    }

    private(set) var bar: Bar
    private(set) var highlights: HighlightsState = .loading
    /// The signed-in user's own pour rating, once loaded.
    private(set) var myRating: Int?
    private(set) var isSavingRating = false
    private(set) var ratingError: String?
    var isPlanPlaceholderPresented = false
    var isRatePickerPresented = false

    private let barService: any BarService
    /// Called with the bar after a rating changed its aggregates, so the map can update the pin.
    private let onBarUpdated: (Bar) -> Void

    init(bar: Bar, barService: any BarService, onBarUpdated: @escaping (Bar) -> Void = { _ in }) {
        self.bar = bar
        self.barService = barService
        self.onBarUpdated = onBarUpdated
    }

    func load() async {
        async let mine: Void = loadMyRating()
        async let crew: Void = loadHighlights()
        _ = await (mine, crew)
    }

    private func loadMyRating() async {
        myRating = try? await barService.myRating(barId: bar.id)
    }

    /// Saves (or changes) the user's rating. Returns true when it worked, so the picker can close.
    func rate(_ rating: Int) async -> Bool {
        isSavingRating = true
        ratingError = nil
        defer { isSavingRating = false }
        do {
            apply(try await barService.rateBar(id: bar.id, rating: rating))
            myRating = rating
            return true
        } catch {
            ratingError = error.errorDescription
            return false
        }
    }

    func clearRating() async -> Bool {
        isSavingRating = true
        ratingError = nil
        defer { isSavingRating = false }
        do {
            apply(try await barService.clearRating(barId: bar.id))
            myRating = nil
            return true
        } catch {
            ratingError = error.errorDescription
            return false
        }
    }

    private func apply(_ updated: Bar) {
        bar = updated
        onBarUpdated(updated)
    }

    func loadHighlights() async {
        highlights = .loading
        do {
            highlights = .loaded(try await barService.crewHighlights(barId: bar.id))
        } catch {
            highlights = .failed(error.errorDescription ?? "Couldn't load your crew's scores.")
        }
    }

    func openDirections() {
        let item = MKMapItem(location: CLLocation(latitude: bar.lat, longitude: bar.lng), address: nil)
        item.name = bar.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    /// Events arrive in phase 06; for now "Plan here" explains that.
    func planHere() {
        isPlanPlaceholderPresented = true
    }
}

/// Name, address and status of a bar, the crew's best splits there, Directions and Plan here.
struct BarDetailSheet: View {
    @State private var model: BarDetailModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: BarDetailModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header

                PourRatingCard(
                    average: model.bar.ratingAvg,
                    count: model.bar.ratingCount ?? 0,
                    myRating: model.myRating
                ) { model.isRatePickerPresented = true }

                HStack(spacing: Spacing.s) {
                    PrimaryButton("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: model.openDirections)
                    SecondaryButton("Plan here", systemImage: "calendar.badge.plus", action: model.planHere)
                        // The button's raised fill matches the sheet, so outline it.
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                                .strokeBorder(.foamFaint, lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Your crew's best here")
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    highlights
                }

                if model.bar.source == .osm {
                    Text("Bar data © OpenStreetMap contributors")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.l)
            .padding(.bottom, Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { await model.load() }
        .sheet(isPresented: $model.isRatePickerPresented) {
            RatePourSheet(model: model)
        }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.highlights)
        .alert("Plan a night here", isPresented: $model.isPlanPlaceholderPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Planning nights out with your crew is coming soon.")
        }
        .presentationDetents([.medium, .large])
        // At medium the map stays usable, so tapping another pin switches bars.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(model.bar.name)
                .textStyle(.display)
                .foregroundStyle(.foam)
            if let address = model.bar.address {
                Text(address)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            BarStatusBadge(status: model.bar.status)
                .padding(.top, Spacing.xxs)
        }
    }

    @ViewBuilder
    private var highlights: some View {
        switch model.highlights {
        case .loading:
            VStack(spacing: Spacing.xs) {
                ForEach(0..<3, id: \.self) { _ in HighlightSkeletonRow() }
            }
            .transition(.opacity)
        case .failed(let message):
            ErrorBanner(message: message) {
                Task { await model.loadHighlights() }
            }
        case .loaded(let rows) where rows.isEmpty:
            Card {
                HStack(alignment: .top, spacing: Spacing.s) {
                    Image(systemName: "trophy")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.foamMuted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("No splits here yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text("When someone in your crew scores a split here, the best ones show up.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        case .loaded(let rows):
            VStack(spacing: Spacing.xs) {
                ForEach(rows) { HighlightRow(highlight: $0) }
            }
            .transition(.opacity)
        }
    }
}

/// "Confirmed" once someone scored a split here; otherwise a quieter "Not confirmed yet".
struct BarStatusBadge: View {
    let status: BarStatus

    var body: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: status == .confirmed ? "checkmark.seal.fill" : "questionmark.circle")
                .symbolRenderingMode(.hierarchical)
            Text(status == .confirmed ? "Confirmed" : "Not confirmed yet")
        }
        .textStyle(.caption)
        .foregroundStyle(status == .confirmed ? Color.moss : Color.foamMuted)
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.xxs)
        .overlay {
            Capsule().strokeBorder(status == .confirmed ? Color.moss.opacity(0.5) : Color.foamMuted.opacity(0.5), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(status == .confirmed ? "" : "A bar is confirmed after its first scored split.")
    }
}

private struct HighlightRow: View {
    let highlight: CrewHighlight

    var body: some View {
        Card(padding: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Avatar(name: highlight.displayName, color: highlight.avatarColor, size: .m)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(highlight.displayName)
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                        .lineLimit(1)
                    HStack(spacing: Spacing.xs) {
                        Text(highlight.createdAt, format: .dateTime.day().month(.abbreviated).year())
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                        if highlight.isUnbranded { NoGBadge() }
                    }
                }
                Spacer(minLength: Spacing.xs)
                ScoreBadge(score: highlight.score, tier: highlight.tier)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HighlightSkeletonRow: View {
    var body: some View {
        Card(padding: Spacing.s) {
            HStack(spacing: Spacing.s) {
                SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SkeletonBlock(width: 140)
                    SkeletonBlock(width: 80, height: 12)
                }
                Spacer()
                SkeletonBlock(width: 48, height: 24, cornerRadius: 12)
            }
        }
    }
}

#Preview("With highlights") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarDetailSheet(model: BarDetailModel(bar: Bar.samples[0], barService: MockBarService()))
        }
        .preferredColorScheme(.dark)
}

#Preview("No highlights") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarDetailSheet(model: BarDetailModel(bar: Bar.samples[2], barService: MockBarService()))
        }
        .preferredColorScheme(.dark)
}

#Preview("Error") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarDetailSheet(model: BarDetailModel(bar: Bar.samples[1], barService: MockBarService(failure: .network)))
        }
        .preferredColorScheme(.dark)
}
