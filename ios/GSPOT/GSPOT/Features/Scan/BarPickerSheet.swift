import CoreLocation
import SwiftUI

@Observable @MainActor
final class BarPickerModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var knownBars: [NearbyBar] = []
    private(set) var places: [PlaceResult] = []
    private(set) var addingPlaceId: String?
    private(set) var addError: String?

    let location: CLLocation?
    private let barService: any BarService

    init(barService: any BarService, location: CLLocation?) {
        self.barService = barService
        self.location = location
    }

    func load() async {
        guard let location else {
            state = .loaded
            return
        }
        state = .loading
        let coordinate = location.coordinate
        do {
            knownBars = try await barService.nearestBars(
                lat: coordinate.latitude, lng: coordinate.longitude, radiusM: ScanModel.nearbyRadiusM, maxResults: 10
            )
            // Apple Maps is a bonus: if it fails, the known bars still show.
            let nearby = (try? await barService.nearbyPlaces(around: coordinate, radiusM: ScanModel.nearbyRadiusM)) ?? []
            let known = knownBars.map(\.bar)
            places = nearby.filter { place in
                !known.contains { $0.name.localizedCaseInsensitiveCompare(place.name) == .orderedSame }
            }
            state = .loaded
        } catch {
            state = .failed(error.errorDescription ?? "Couldn't find bars nearby.")
        }
    }

    func distance(to coordinate: CLLocationCoordinate2D) -> CLLocationDistance? {
        location?.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    /// Adds an Apple Maps place as a bar (or finds it already there) and returns it.
    func add(_ place: PlaceResult) async -> Bar? {
        addingPlaceId = place.id
        addError = nil
        defer { addingPlaceId = nil }
        do {
            return try await barService.addBar(place.newBar).bar
        } catch {
            addError = error.errorDescription
            return nil
        }
    }
}

/// "Where are you?": nearby known bars, nearby Apple Maps places, or not at a bar.
struct BarPickerSheet: View {
    let current: BarChoice
    let onChoose: (BarChoice) -> Void

    @State private var model: BarPickerModel

    init(model: BarPickerModel, current: BarChoice, onChoose: @escaping (BarChoice) -> Void) {
        _model = State(initialValue: model)
        self.current = current
        self.onChoose = onChoose
    }

    var body: some View {
        NavigationStack {
            List {
                if let addError = model.addError {
                    ErrorBanner(message: addError)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                content
                Section {
                    Button { onChoose(.notAtBar) } label: {
                        PickerRow(
                            title: "Not at a bar",
                            subtitle: "Still scored, but it won't count for the leaderboard",
                            systemImage: "mappin.slash",
                            isSelected: current == .notAtBar
                        )
                    }
                }
                .listRowBackground(Color.surface)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Where are you?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await model.load() }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surfaceRaised)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            Section {
                ForEach(Array(PickerRowSkeleton.titleWidths.enumerated()), id: \.offset) { index, width in
                    PickerRowSkeleton(titleWidth: width)
                        // One VoiceOver stop for the whole placeholder list.
                        .accessibilityElement()
                        .accessibilityLabel("Looking for bars nearby")
                        .accessibilityHidden(index > 0)
                }
            }
            .listRowBackground(Color.surface)
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        case .loaded where model.location == nil:
            Section {
                Text("Turn on location to find the bar you're at.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            .listRowBackground(Color.surface)
        case .loaded where model.knownBars.isEmpty && model.places.isEmpty:
            Section {
                Text("No bars within \(Int(ScanModel.nearbyRadiusM)) m. Add yours from the map.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            .listRowBackground(Color.surface)
        case .loaded:
            if !model.knownBars.isEmpty {
                Section("On the map") {
                    ForEach(model.knownBars) { nearby in
                        Button { onChoose(.bar(nearby.bar)) } label: {
                            PickerRow(
                                title: nearby.bar.name,
                                subtitle: distanceText(nearby.distanceM),
                                systemImage: "mappin.circle",
                                isSelected: current.bar?.id == nearby.bar.id
                            )
                        }
                    }
                }
                .listRowBackground(Color.surface)
            }
            if !model.places.isEmpty {
                Section("Nearby on Apple Maps") {
                    ForEach(model.places) { place in
                        Button {
                            Task {
                                if let bar = await model.add(place) { onChoose(.bar(bar)) }
                            }
                        } label: {
                            PickerRow(
                                title: place.name,
                                subtitle: [place.address, model.distance(to: place.coordinate).map(distanceText)]
                                    .compactMap(\.self).joined(separator: " · "),
                                systemImage: "plus.circle",
                                isSelected: false,
                                isLoading: model.addingPlaceId == place.id
                            )
                        }
                        .disabled(model.addingPlaceId != nil)
                    }
                }
                .listRowBackground(Color.surface)
            }
        }
    }

    private func distanceText(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

private struct PickerRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let isSelected: Bool
    var isLoading = false

    @ScaledMetric(relativeTo: .headline) private var iconWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: systemImage)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foamMuted)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.headline).foregroundStyle(.foam).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).textStyle(.caption).foregroundStyle(.foamMuted).lineLimit(2)
                }
            }
            Spacer(minLength: Spacing.xs)
            if isLoading {
                ProgressView().tint(.foam)
            } else if isSelected {
                Image(systemName: "checkmark").foregroundStyle(.foam).accessibilityHidden(true)
            }
        }
        .frame(minHeight: Spacing.minTouchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A `PickerRow`-shaped placeholder while the nearby bars load.
private struct PickerRowSkeleton: View {
    /// Three rows of slightly different lengths.
    static let titleWidths: [CGFloat] = [160, 120, 140]

    let titleWidth: CGFloat

    @ScaledMetric(relativeTo: .headline) private var iconWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: Spacing.s) {
            SkeletonBlock(width: 22, height: 22, cornerRadius: 11)
                .frame(width: iconWidth)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: titleWidth, height: 14)
                SkeletonBlock(width: titleWidth * 0.6, height: 10)
            }
            Spacer(minLength: Spacing.xs)
        }
        .frame(minHeight: Spacing.minTouchTarget)
    }
}

#Preview {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarPickerSheet(
                model: BarPickerModel(
                    barService: MockBarService(),
                    location: CLLocation(latitude: 52.3699, longitude: 4.8971)
                ),
                current: .bar(Bar.samples[0]),
                onChoose: { _ in }
            )
        }
        .preferredColorScheme(.dark)
}
