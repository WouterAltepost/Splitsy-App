import CoreLocation
import SwiftUI

/// Your favourite bars, nearest to the middle of the map first. Tapping one shows it on the map; swiping
/// (or the heart) removes it. Sits next to "Best pours nearby" on the map.
struct FavoriteBarsSheet: View {
    let model: MapModel
    let onSelect: (Bar) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var favorites: BarFavorites { model.favorites }

    var body: some View {
        NavigationStack {
            content
                .screenBackground()
                .navigationTitle("Your favourites")
                .navigationBarTitleDisplayMode(.inline)
        }
        .task { await favorites.load() }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: favorites.ids)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: favorites.hasLoaded)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surfaceRaised)
    }

    @ViewBuilder
    private var content: some View {
        let bars = model.favoriteBars
        if !favorites.hasLoaded && bars.isEmpty {
            VStack(spacing: Spacing.xs) {
                ForEach(0..<4, id: \.self) { _ in
                    Card(padding: Spacing.s) {
                        HStack {
                            SkeletonBlock(width: 28, height: 28, cornerRadius: 14)
                            SkeletonBlock(width: 160)
                            Spacer()
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
            .accessibilityElement()
            .accessibilityLabel("Loading your favourites")
        } else if bars.isEmpty {
            EmptyState(
                systemImage: "heart",
                title: "No favourites yet",
                message: "Open a bar on the map and tap the heart to keep it here."
            )
        } else {
            List(bars) { bar in
                Button { onSelect(bar) } label: {
                    FavoriteBarRow(bar: bar, distance: distance(to: bar))
                }
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
                .swipeActions {
                    Button("Remove", systemImage: "heart.slash", role: .destructive) {
                        Task { await favorites.toggle(bar.id) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private func distance(to bar: Bar) -> CLLocationDistance? {
        let center = model.mapCenter
        return CLLocation(latitude: center.latitude, longitude: center.longitude)
            .distance(from: CLLocation(latitude: bar.lat, longitude: bar.lng))
    }
}

private struct FavoriteBarRow: View {
    let bar: Bar
    let distance: CLLocationDistance?

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "heart.fill")
                .foregroundStyle(.foam)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(bar.name)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text(subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: Spacing.xs)
            if let average = bar.badgeRating {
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
        let place = bar.address ?? "Stout bar"
        guard let distance else { return place }
        let text = Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        return "\(text) · \(place)"
    }
}

#Preview {
    @Previewable @State var model = MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed))
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) { FavoriteBarsSheet(model: model) { _ in } }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
