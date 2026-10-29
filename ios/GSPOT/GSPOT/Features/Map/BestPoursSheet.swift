import CoreLocation
import SwiftUI

@Observable @MainActor
final class BestPoursModel {
    enum State: Equatable {
        case loading
        case loaded([RatedBar])
        case failed(String)
    }

    private(set) var state: State = .loading
    private let barService: any BarService
    private let center: CLLocationCoordinate2D

    /// How far from the map's centre the list looks.
    static let radiusM: Double = 3_000

    init(barService: any BarService, center: CLLocationCoordinate2D) {
        self.barService = barService
        self.center = center
    }

    func load() async {
        state = .loading
        do {
            state = .loaded(try await barService.bestNearby(lat: center.latitude, lng: center.longitude, radiusM: Self.radiusM))
        } catch {
            state = .failed(error.errorDescription ?? "Couldn't load the best pours.")
        }
    }
}

/// Rated bars near the middle of the map, best weighted rating first. Tapping one shows it on the map.
struct BestPoursSheet: View {
    let onSelect: (Bar) -> Void

    @State private var model: BestPoursModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: BestPoursModel, onSelect: @escaping (Bar) -> Void) {
        _model = State(initialValue: model)
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            content
                .screenBackground()
                .navigationTitle("Best pours nearby")
                .navigationBarTitleDisplayMode(.inline)
        }
        .task { await model.load() }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surfaceRaised)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.xs) {
                ForEach(0..<5, id: \.self) { _ in
                    Card(padding: Spacing.s) {
                        HStack {
                            SkeletonBlock(width: 28, height: 28, cornerRadius: 14)
                            SkeletonBlock(width: 160)
                            Spacer()
                            SkeletonBlock(width: 40, height: 20)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
            .accessibilityElement()
            .accessibilityLabel("Loading rated bars")
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) { Task { await model.load() } }
                Spacer()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
        case .loaded(let bars) where bars.isEmpty:
            EmptyState(
                systemImage: "star",
                title: "No rated bars here yet",
                message: "Rate the pour at a bar you know and it shows up here."
            )
        case .loaded(let bars):
            List(Array(bars.enumerated()), id: \.element.id) { index, rated in
                Button { onSelect(rated.bar) } label: {
                    BestPourRow(rank: index + 1, rated: rated)
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }
}

private struct BestPourRow: View {
    let rank: Int
    let rated: RatedBar

    @ScaledMetric(relativeTo: .body) private var rankWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text("\(rank)")
                .textStyle(.scoreSmall)
                .foregroundStyle(rank == 1 ? Color.gold : Color.foamMuted)
                .frame(minWidth: rankWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(rated.bar.name)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text(subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: Spacing.xs)
            if let average = rated.bar.ratingAvg {
                Text(average, format: .number.precision(.fractionLength(1)))
                    .textStyle(.scoreSmall)
                    .foregroundStyle(.stout)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, Spacing.xxs)
                    .background(.foam, in: Capsule())
                    .accessibilityLabel("pour rating \(average.formatted(.number.precision(.fractionLength(1)))) out of 10")
            }
        }
        .frame(minHeight: Spacing.minTouchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the bar on the map")
    }

    private var subtitle: String {
        let count = rated.bar.ratingCount ?? 0
        let distance = Measurement(value: rated.distanceM, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        return "\(count) \(count == 1 ? "rating" : "ratings") · \(distance)"
    }
}

#Preview {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BestPoursSheet(model: BestPoursModel(barService: MockBarService(), center: Bar.defaultCenter)) { _ in }
        }
        .preferredColorScheme(.dark)
}
