import MapKit
import SwiftUI

@Observable @MainActor
final class MapModel {
    enum Sheet: Identifiable, Hashable {
        case bar(UUID)
        case addBar
        case bestPours
        case favorites
        case filters

        var id: String {
            switch self {
            case .bar(let id): "bar-\(id)"
            case .addBar: "add-bar"
            case .bestPours: "best-pours"
            case .favorites: "favorites"
            case .filters: "filters"
            }
        }
    }

    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// The server-side lookup of the map cells in view (phase 08).
    enum CellState: Equatable {
        /// Nothing to show: the cells are imported, or the view is too wide to import.
        case idle
        /// A cell in view is being looked up for the first time.
        case looking
        /// The lookup failed or took too long; the server keeps trying in the background.
        case failed
        /// The view is outside the region where bars appear by themselves (Europe for now).
        case outside
    }

    /// Everything fetched so far. Merged, never replaced, so pins don't flicker while panning.
    private(set) var barsById: [UUID: Bar] = [:]
    private(set) var loadState: LoadState = .idle
    private(set) var cellState: CellState = .idle
    private(set) var userLocation: CLLocation?
    private(set) var visibleRegion: MKCoordinateRegion?
    private(set) var toast: Toast?
    /// What the map draws: bars and cluster bubbles, regrouped when the camera settles or bars change.
    private(set) var items: [MapItem] = []
    /// The map's width in points, for clustering.
    var mapWidth: CGFloat = 0 {
        didSet { if mapWidth != oldValue { recluster() } }
    }
    var cameraPosition: MapCameraPosition = .region(MapModel.region(around: Bar.defaultCenter))
    var sheet: Sheet?
    /// Crowns held by you or a crew mate, by bar.
    private(set) var crowns: [UUID: CrownPin] = [:]
    /// Bars you rated (phase 11): a small star on their pins. Updated when the bar sheet rates or un-rates.
    private(set) var ratedBarIds: Set<UUID> = []
    /// When every bar was last fetched, so coming back to the app refreshes at most once a minute.
    private var lastFullLoad: Date?
    /// Map filters: only bars known to have every selected feature are shown.
    private(set) var filters: Set<BarFeature> = []
    /// Only bars with a pin rating of 8 or more (`Bar.isTopRated`).
    private(set) var topRatedOnly = false
    /// Only your favourite bars.
    private(set) var favoritesOnly = false

    let barService: any BarService
    let favorites: BarFavorites
    /// For "Plan here" in the bar sheet; `nil` in previews.
    let planner: BarPlanner?
    private let location: any LocationService

    /// What the last successful fetch covered. `nil` forces the next settle to fetch.
    private var loadedBounds: MapBounds?
    /// True once every bar was loaded this session (`allBars`); panning then needs no loads, only the cell
    /// lookups refresh their area quietly.
    private var hasAllBars = false
    private var loadTask: Task<Void, Never>?
    private var cellTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var hasCenteredOnUser = false

    /// Wait this long after the camera settles before fetching, so a quick series of pans makes one call.
    private static let loadDebounce: Duration = .milliseconds(300)
    /// Fetch this much extra on every side, so short pans don't need a new call.
    private static let boundsPadding = 0.5
    /// `bars_in_bounds` returns at most this many rows. A full page means there may be more.
    private static let pageLimit = 500
    /// Ask about the cells in view once the camera has been still this long.
    private static let cellDebounce: Duration = .milliseconds(700)
    /// While a cell is being looked up, check again this often for the first `cellFastPolls` checks
    /// (about two minutes), then every `cellSlowPollInterval`. A city is many cells and the server fetches
    /// them one at a time, so a big area can take 15 minutes or more on a busy day.
    private static let cellPollInterval: Duration = .seconds(4)
    private static let cellFastPolls = 30
    private static let cellSlowPollInterval: Duration = .seconds(15)
    /// Stop checking after this many checks in total (about 20 minutes). The import carries on on the
    /// server, so the bars are there on the next visit; this isn't shown as a failure.
    private static let cellPollLimit = 102
    /// The span the map uses when it centers on the user or a bar.
    private static let focusMeters: CLLocationDistance = 1800
    /// Camera height that shows about `focusMeters` across on a phone.
    private static let focusCameraDistance: CLLocationDistance = 3600

    init(barService: any BarService, location: any LocationService, planner: BarPlanner? = nil, favorites: BarFavorites? = nil) {
        self.barService = barService
        self.favorites = favorites ?? BarFavorites(bars: barService)
        self.location = location
        self.planner = planner
    }

    var permission: LocationPermission { location.permission }

    var bars: [Bar] { Array(barsById.values) }

    /// The bars that pass the filters. The open bar always stays, so its pin doesn't vanish under the sheet.
    var shownBars: [Bar] {
        guard hasFilters else { return bars }
        return bars.filter { bar in bar.id == selectedBarId || passesFilters(bar) }
    }

    private func passesFilters(_ bar: Bar) -> Bool {
        (!topRatedOnly || bar.isTopRated)
            && (!favoritesOnly || favorites.contains(bar.id))
            && filters.allSatisfy { bar.value(of: $0) == true }
    }

    var hasFilters: Bool { !filters.isEmpty || topRatedOnly || favoritesOnly }

    /// For the badge on the Filters button.
    var activeFilterCount: Int { filters.count + (topRatedOnly ? 1 : 0) + (favoritesOnly ? 1 : 0) }

    /// Bars in view that pass the filters, for "Show N bars" in the filter sheet.
    var matchingBarsInView: Int {
        guard let visibleRegion else { return 0 }
        let visible = MapBounds(region: visibleRegion)
        return bars.filter { visible.contains($0.coordinate) && passesFilters($0) }.count
    }

    func isOn(_ feature: BarFeature) -> Bool { filters.contains(feature) }

    func toggle(_ feature: BarFeature) {
        if filters.contains(feature) { filters.remove(feature) } else { filters.insert(feature) }
        recluster()
    }

    func toggleTopRated() {
        topRatedOnly.toggle()
        recluster()
    }

    func toggleFavoritesOnly() {
        favoritesOnly.toggle()
        recluster()
    }

    func clearFilters() {
        filters = []
        topRatedOnly = false
        favoritesOnly = false
        recluster()
    }

    /// A heart changed somewhere (bar sheet, list): the favourites filter may show other pins now.
    func favoritesChanged() {
        if favoritesOnly { recluster() }
    }

    /// Your favourites that are on the map, nearest to the middle of the map first.
    var favoriteBars: [Bar] {
        let center = CLLocation(latitude: mapCenter.latitude, longitude: mapCenter.longitude)
        return favorites.ids.compactMap { barsById[$0] }
            .sorted { center.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) < center.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lng)) }
    }

    /// The map's heart (feedback round 5): turns the favourites filter on and lists them. Tapped again while
    /// the filter is on, it turns the filter off. With no favourites yet, only the list opens (its empty state
    /// explains the heart), so the map doesn't go blank.
    func tapFavorites() {
        if favoritesOnly {
            favoritesOnly = false
            recluster()
            return
        }
        if !(favorites.hasLoaded && favorites.ids.isEmpty) {
            favoritesOnly = true
            recluster()
        }
        sheet = .favorites
    }

    func showFilters() {
        sheet = .filters
    }

    var selectedBarId: UUID? {
        if case .bar(let id) = sheet { id } else { nil }
    }

    /// Recomputed when the camera stops, the bars or the selection change; never while the map is moving.
    /// Only the bars in and around the view become pins (`BarClusterer`).
    private func recluster() {
        let next = BarClusterer.items(for: shownBars, region: visibleRegion, mapWidth: mapWidth, excluding: selectedBarId)
        if next != items { items = next }
    }

    func bar(id: UUID) -> Bar? { barsById[id] }

    /// True once a fetch for the current view finished and nothing is in it.
    var isVisibleAreaEmpty: Bool {
        guard loadState == .loaded, let visibleRegion else { return false }
        let visible = MapBounds(region: visibleRegion)
        return !barsById.values.contains { visible.contains($0.coordinate) }
    }

    /// True when there are bars in view, but none pass the filters.
    var filtersHideEverything: Bool {
        guard hasFilters, loadState == .loaded, let visibleRegion else { return false }
        let visible = MapBounds(region: visibleRegion)
        return !shownBars.contains { visible.contains($0.coordinate) }
    }

    // MARK: Lifecycle

    /// Runs while the map is on screen: asks for permission once, then follows the user's location.
    func run() async {
        if location.permission == .notDetermined {
            _ = await location.requestWhenInUsePermission()
        }
        guard location.permission == .allowed else { return }

        // Bars may have changed since the map was last visible.
        loadedBounds = nil
        Task { await loadCrowns() }
        Task { await favorites.load() }
        Task { await loadRatedBars() }
        // The saved copy shows right away; the full refresh runs in the background.
        if barsById.isEmpty { await showSavedBars() }
        Task { await loadAllBars() }
        if let visibleRegion {
            scheduleLoad(for: visibleRegion, debounce: false)
            scheduleCellCheck(for: visibleRegion)
        }

        for await fix in location.locationUpdates() {
            userLocation = fix
            if !hasCenteredOnUser {
                hasCenteredOnUser = true
                cameraPosition = .region(Self.region(around: fix.coordinate))
            }
        }
    }

    // MARK: Loading

    func cameraSettled(_ region: MKCoordinateRegion) {
        visibleRegion = region
        recluster()
        scheduleLoad(for: region, debounce: true)
        scheduleCellCheck(for: region)
    }

    func retry() {
        guard let visibleRegion else { return }
        loadedBounds = nil
        scheduleLoad(for: visibleRegion, debounce: false)
    }

    /// "Try again" after a failed lookup.
    func retryCells() {
        guard let visibleRegion else { return }
        cellState = .idle
        scheduleCellCheck(for: visibleRegion, debounce: false)
    }

    /// Pins from the last visit, before the network answers.
    private func showSavedBars() async {
        let saved = await Task.detached(priority: .userInitiated) { BarCache.load() }.value
        guard barsById.isEmpty, !saved.isEmpty else { return }
        for bar in saved { barsById[bar.id] = bar }
        loadState = .loaded
        recluster()
    }

    /// Every bar in one go (a few thousand), so zoomed-out cities show their clusters at once. Replaces the
    /// map's set, so removed bars disappear, and saves it for the next launch.
    private func loadAllBars() async {
        guard let all = try? await barService.allBars() else { return }  // in-view loads still work
        var next: [UUID: Bar] = [:]
        for bar in all { next[bar.id] = bar }
        barsById = next
        hasAllBars = true
        lastFullLoad = .now
        loadState = .loaded
        recluster()
        Task.detached(priority: .utility) { BarCache.save(all) }
    }

    private func scheduleLoad(for region: MKCoordinateRegion, debounce: Bool) {
        if hasAllBars { return }
        let visible = MapBounds(region: region)
        if let loadedBounds, loadedBounds.contains(visible) { return }

        loadTask?.cancel()
        loadTask = Task {
            if debounce {
                try? await Task.sleep(for: Self.loadDebounce)
                guard !Task.isCancelled else { return }
            }
            await load(visible.padded(by: Self.boundsPadding))
        }
    }

    /// `quiet` refreshes without the "Loading bars…" pill, for bars arriving while a cell is looked up.
    private func load(_ bounds: MapBounds, quiet: Bool = false) async {
        if !quiet { loadState = .loading }
        do {
            let fetched = try await barService.barsInBounds(bounds)
            guard !Task.isCancelled else { return }
            for bar in fetched { barsById[bar.id] = bar }
            recluster()
            loadedBounds = fetched.count < Self.pageLimit ? bounds : nil
            loadState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            if !quiet { loadState = .failed(error.errorDescription ?? "Couldn't load bars.") }
        }
    }

    // MARK: Cells

    /// Off since 12 Nov 2026 (Wouter): there are enough bars in the database for now, and the checks on every
    /// camera stop (plus polling while an area imports) added work while moving the map. Set to true to let
    /// the map look up new areas again; the server pipeline (`request_bar_cells`, `import-bars`) is unchanged.
    static let looksUpNewAreas = false

    /// Asks the server about the cells in view. A cell nobody has looked at yet is fetched from OpenStreetMap
    /// once; this keeps checking until it's done and pulls in its bars as they arrive.
    private func scheduleCellCheck(for region: MKCoordinateRegion, debounce: Bool = true) {
        guard Self.looksUpNewAreas else { return }
        let visible = MapBounds(region: region)
        cellTask?.cancel()
        cellTask = Task {
            if debounce {
                try? await Task.sleep(for: Self.cellDebounce)
                guard !Task.isCancelled else { return }
            }
            await checkCells(visible)
        }
    }

    private func checkCells(_ visible: MapBounds) async {
        var wasLooking = false
        for poll in 0..<Self.cellPollLimit {
            if poll > 0 {
                try? await Task.sleep(for: poll < Self.cellFastPolls ? Self.cellPollInterval : Self.cellSlowPollInterval)
                guard !Task.isCancelled else { return }
            }
            let summary: BarCellSummary
            do {
                summary = try await barService.requestBarCells(visible)
            } catch {
                // The bars already on the map still work; the lookup is a background nicety.
                guard !Task.isCancelled else { return }
                cellState = wasLooking ? .failed : .idle
                return
            }
            guard !Task.isCancelled else { return }

            if summary.pending > 0 {
                cellState = .looking
                if wasLooking { await load(visible.padded(by: Self.boundsPadding), quiet: true) }
                wasLooking = true
                continue
            }
            if wasLooking { await load(visible.padded(by: Self.boundsPadding), quiet: true) }
            guard !Task.isCancelled else { return }
            if summary.isOutsideRegion {
                cellState = .outside
            } else if summary.failed > 0 {
                cellState = .failed
            } else {
                cellState = .idle
            }
            return
        }
        // Still busy after all that: the server keeps going, so this is no failure. Pull in what's there.
        await load(visible.padded(by: Self.boundsPadding), quiet: true)
        if !Task.isCancelled { cellState = .idle }
    }

    // MARK: Camera

    /// Back to the user, north up and flat, even when the map was rotated or tilted.
    func recenter() {
        guard let userLocation else {
            cameraPosition = .userLocation(fallback: cameraPosition)
            return
        }
        cameraPosition = .camera(MapCamera(
            centerCoordinate: userLocation.coordinate, distance: Self.focusCameraDistance, heading: 0, pitch: 0
        ))
    }

    /// Centers a bar in the top half of the screen, so the medium sheet doesn't cover it.
    private func focus(on bar: Bar) {
        let span = visibleRegion?.span ?? Self.region(around: bar.coordinate).span
        let center = CLLocationCoordinate2D(latitude: bar.lat - span.latitudeDelta * 0.22, longitude: bar.lng)
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private static func region(around coordinate: CLLocationCoordinate2D) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate, latitudinalMeters: focusMeters, longitudinalMeters: focusMeters)
    }

    // MARK: Selection and sheets

    /// From the map's own selection binding.
    func select(_ id: UUID?) {
        guard let id else {
            if selectedBarId != nil { sheet = nil }
            recluster()
            return
        }
        sheet = .bar(id)
        recluster()
        if let bar = barsById[id], let visibleRegion, bar.lat < visibleRegion.center.latitude {
            focus(on: bar)
        }
    }

    /// A cluster bubble was tapped: zoom in until its bars spread out.
    func zoom(into cluster: BarCluster) {
        cameraPosition = .region(cluster.region)
    }

    /// The bar sheet closed by a swipe: put its bar back into clusters.
    /// A scan elsewhere may have taken or lost a crown; failures just keep the old ones.
    func loadCrowns() async {
        guard let pins = try? await barService.crownPins() else { return }
        crowns = Dictionary(pins.map { ($0.barId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func sheetDismissed() {
        recluster()
        Task { await loadCrowns() }
    }

    func showAddBar() {
        sheet = .addBar
    }

    func showBestPours() {
        sheet = .bestPours
    }

    /// The middle of what's on screen, for "Best pours nearby".
    var mapCenter: CLLocationCoordinate2D {
        visibleRegion?.center ?? userLocation?.coordinate ?? Bar.defaultCenter
    }

    private func loadRatedBars() async {
        guard let ids = try? await barService.myRatedBarIds() else { return }
        ratedBarIds = ids
    }

    func ratingChanged(barId: UUID, isRated: Bool) {
        if isRated { ratedBarIds.insert(barId) } else { ratedBarIds.remove(barId) }
    }

    /// Back in the foreground, or a map-tip outcome was just shown (phase 11): fetch every bar again, so a
    /// suggestion that was approved or turned down shows as it is now instead of after the next launch.
    /// `force` skips the once-a-minute limit (after a notice the change is certain).
    func refreshBars(force: Bool = false) {
        guard hasAllBars || force else { return }
        if !force, let lastFullLoad, Date.now.timeIntervalSince(lastFullLoad) < 60 { return }
        lastFullLoad = .now
        Task { await loadAllBars() }
        Task { await loadCrowns() }
        Task { await loadRatedBars() }
    }

    /// A rating changed a bar's aggregates: refresh its pin.
    func updateBar(_ bar: Bar) {
        barsById[bar.id] = bar
        recluster()
    }

    /// From "Best pours nearby": show that bar on the map with its sheet.
    func selectFromList(_ bar: Bar) {
        barsById[bar.id] = bar
        focus(on: bar)
        sheet = .bar(bar.id)
        recluster()
    }

    func finishAdding(_ result: AddBarResult) {
        let bar = result.bar
        barsById[bar.id] = bar
        switch result {
        case .added(let added) where added.isPending:
            show(Toast(message: "Suggested. We'll check it soon", systemImage: "clock.fill"))
        case .added: show(Toast(message: "Added to the map", systemImage: "checkmark.circle.fill"))
        case .alreadyOnMap(let existing) where existing.isPending:
            show(Toast(message: "You already suggested it", systemImage: "clock.fill"))
        case .alreadyOnMap: show(Toast(message: "Already on the map", systemImage: "mappin.circle.fill"))
        }
        focus(on: bar)
        sheet = .bar(bar.id)
        recluster()
    }

    // MARK: Toast

    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let message: String
        let systemImage: String
    }

    private func show(_ toast: Toast) {
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self.toast = nil
        }
    }
}

/// Builds the map's model once from the app's services.
struct MapTab: View {
    let me: UUID

    @Environment(AppEnvironment.self) private var environment
    @State private var model: MapModel?

    var body: some View {
        if let model {
            MapScreen(model: model)
        } else {
            Color.stout.ignoresSafeArea()
                .onAppear {
                    model = MapModel(
                        barService: environment.bars,
                        location: environment.location,
                        planner: BarPlanner(groups: environment.groups, reminders: environment.reminders, me: me),
                        favorites: environment.favorites
                    )
                }
        }
    }
}

/// The Map tab: stout bars around the user, the bar sheet and Add Bar.
struct MapScreen: View {
    @State private var model: MapModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Optional, so previews without it still work.
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.openURL) private var openURL

    init(model: MapModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            switch model.permission {
            case .denied:
                EmptyState(
                    systemImage: "location.slash",
                    title: "Turn on location",
                    message: "Splitsy needs your location to show stout bars near you. It's only used while the app is open.",
                    actionTitle: "Open Settings"
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .screenBackground()
            case .allowed, .notDetermined:
                map
            }
        }
        .task(id: model.permission) { await model.run() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshBars() }
        }
        .onChange(of: environment?.barsRefreshToken) { _, _ in model.refreshBars(force: true) }
        .sheet(item: $model.sheet, onDismiss: model.sheetDismissed) { sheet in
            switch sheet {
            case .bar(let id):
                if let bar = model.bar(id: id) {
                    BarDetailSheet(model: BarDetailModel(
                        bar: bar, barService: model.barService, planner: model.planner, onBarUpdated: model.updateBar,
                        onRatingChanged: model.ratingChanged
                    ))
                }
            case .filters:
                MapFiltersSheet(model: model)
            case .favorites:
                FavoriteBarsSheet(model: model, onSelect: model.selectFromList)
            case .bestPours:
                BestPoursSheet(
                    model: BestPoursModel(barService: model.barService, center: model.mapCenter),
                    onSelect: model.selectFromList
                )
            case .addBar:
                AddBarSheet(
                    model: AddBarModel(
                        barService: model.barService,
                        region: model.visibleRegion ?? MKCoordinateRegion(
                            center: Bar.defaultCenter, latitudinalMeters: 2000, longitudinalMeters: 2000
                        ),
                        origin: model.userLocation,
                        knownBars: model.bars
                    ),
                    onFinish: model.finishAdding
                )
            }
        }
    }

    private var map: some View {
        Map(position: $model.cameraPosition, selection: Binding(get: { model.selectedBarId }, set: { model.select($0) })) {
            UserAnnotation()
            ForEach(model.items) { item in
                switch item {
                case .bar(let bar):
                    Annotation(bar.name, coordinate: bar.coordinate, anchor: .bottom) {
                        BarPin(
                            name: bar.name, status: bar.status, isSelected: model.selectedBarId == bar.id,
                            rating: bar.badgeRating, crown: model.crowns[bar.id], isPending: bar.isPending,
                            isFavorite: model.favorites.contains(bar.id), isRated: model.ratedBarIds.contains(bar.id)
                        )
                    }
                    .tag(bar.id)
                case .cluster(let cluster):
                    Annotation("\(cluster.bars.count) bars", coordinate: cluster.coordinate, anchor: .center) {
                        Button {
                            withAnimation(Motion.respecting(reduceMotion, Motion.standard)) { model.zoom(into: cluster) }
                        } label: {
                            ClusterPin(count: cluster.bars.count)
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.mapWidth = $0 }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
        .onMapCameraChange(frequency: .onEnd) { context in
            model.cameraSettled(context.region)
        }
        .sensoryFeedback(Haptics.pinSelect, trigger: model.selectedBarId) { _, new in new != nil }
        .sensoryFeedback(Haptics.barAdded, trigger: model.toast) { _, new in new != nil }
        .overlay(alignment: .top) {
            VStack(spacing: Spacing.xs) {
                filterBar
                statusOverlay
            }
        }
        .overlay(alignment: .bottomTrailing) { controls }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.loadState)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.cellState)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.toast)
        .onChange(of: model.favorites.ids) { _, _ in model.favoritesChanged() }
    }

    /// One clear Filters button; the filters themselves live in a sheet. Shows how many are on.
    private var filterBar: some View {
        HStack(spacing: Spacing.xs) {
            FiltersButton(activeCount: model.activeFilterCount, action: model.showFilters)
            if model.hasFilters {
                Button("Clear", action: model.clearFilters)
                    .textStyle(.callout)
                    .foregroundStyle(.foam)
                    .padding(.horizontal, Spacing.s)
                    .frame(minHeight: Spacing.minTouchTarget - 8)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .frame(minHeight: Spacing.minTouchTarget)
                    .accessibilityLabel("Clear filters")
                    .transition(Motion.transition(reduceMotion, .opacity.combined(with: .scale(scale: 0.9))))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.xs)
        .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.hasFilters)
        .sensoryFeedback(Haptics.selection, trigger: model.activeFilterCount)
    }

    @ViewBuilder
    private var statusOverlay: some View {
        Group {
            if let toast = model.toast {
                StatusPill(text: toast.message, systemImage: toast.systemImage)
                    .id(toast.id)
            } else if case .failed(let message) = model.loadState {
                ErrorBanner(message: message, retry: model.retry)
                    .background(.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            } else if model.loadState == .loading {
                StatusPill(text: "Loading bars…", showsSpinner: true)
            } else if model.cellState == .looking {
                StatusPill(text: "Looking for stout bars here…", showsSpinner: true)
            } else if model.cellState == .failed {
                Chip("Couldn't look for bars here. Try again", systemImage: "arrow.clockwise", style: .glass, action: model.retryCells)
            } else if model.filtersHideEverything {
                Chip("No matching bars here. Clear filters", systemImage: "xmark", style: .glass, action: model.clearFilters)
            } else if model.isVisibleAreaEmpty && model.cellState == .outside {
                Chip("Europe only for now. Suggest a bar here", systemImage: "plus", style: .glass, action: model.showAddBar)
            } else if model.isVisibleAreaEmpty {
                Chip("No bars here yet. Suggest one", systemImage: "plus", style: .glass, action: model.showAddBar)
            }
        }
        .transition(Motion.transition(reduceMotion, .move(edge: .top).combined(with: .opacity)))
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.xs)
    }

    private var controls: some View {
        GlassEffectContainer(spacing: Spacing.s) {
            VStack(spacing: Spacing.s) {
                MapGlassButton(systemImage: "star.fill", accessibilityLabel: "Best pours nearby", action: model.showBestPours)
                MapGlassButton(
                    systemImage: "heart.fill",
                    accessibilityLabel: model.favoritesOnly ? "Show all bars" : "Show your favourite bars",
                    isOn: model.favoritesOnly,
                    action: model.tapFavorites
                )
                MapGlassButton(systemImage: "location.fill", accessibilityLabel: "Center on my location") {
                    withAnimation(Motion.respecting(reduceMotion, Motion.standard)) { model.recenter() }
                }
                    .disabled(model.permission != .allowed)
                MapGlassButton(systemImage: "plus", accessibilityLabel: "Suggest a bar", action: model.showAddBar)
            }
        }
        .padding(.trailing, Spacing.screen)
        .padding(.bottom, Spacing.m)
    }
}

/// A round floating control over the map.
private struct MapGlassButton: View {
    let systemImage: String
    let accessibilityLabel: String
    /// A filter that's on: the glyph turns ruby.
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isOn ? Color.ruby : Color.foam)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                // A plain button only takes taps on drawn pixels: without this, only the glyph itself
                // reacted, so the thin plus and star mostly missed while the glass still wobbled.
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A small glass pill at the top of the map for loading and confirmations.
private struct StatusPill: View {
    let text: String
    var systemImage: String?
    var showsSpinner = false

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if showsSpinner {
                ProgressView().controlSize(.small).tint(.foam)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foam)
                    .accessibilityHidden(true)
            }
            Text(text)
                .textStyle(.callout)
                .foregroundStyle(.foam)
        }
        .padding(.horizontal, Spacing.m)
        .frame(minHeight: 36)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Map") {
    MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed)))
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Looking for bars") {
    MapScreen(model: MapModel(
        barService: MockBarService(bars: [], cellLookups: .max),
        location: MockLocationService(permission: .allowed)
    ))
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Outside Europe") {
    MapScreen(model: MapModel(
        barService: MockBarService(bars: [], outsideRegion: true),
        location: MockLocationService(permission: .allowed)
    ))
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Location denied") {
    MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .denied)))
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
