import MapKit
import SwiftUI

/// What "Plan here" needs: your crews, the reminders, and who you are.
@MainActor
struct BarPlanner {
    let groups: any GroupService
    let reminders: EventReminders
    let me: UUID
}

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
    var isRatePickerPresented = false

    // Photos: a street-level Look Around view of the front, and Apple Maps' own place card (with its photos).
    enum PhotoState: Equatable {
        case loading
        /// Apple has no street-level imagery here.
        case none
        case loaded(MKLookAroundScene)
    }

    private(set) var photo: PhotoState = .loading
    /// Google Places photos (inside and out), after the street view in the gallery. Empty until loaded or without any.
    private(set) var googlePhotos: [BarPhoto] = []
    private(set) var isLoadingGooglePhotos = true
    /// The bar as a point of interest in Apple Maps, when it can be found near the pin.
    private(set) var place: MKMapItem?
    /// Set to open Apple Maps' place card in the app.
    var placeCard: MKMapItem?

    // The bar's crown within your crews.
    enum CrownState: Equatable {
        case loading
        /// Nobody in your crews has scored here yet (or you have no crew mates).
        case none
        case loaded(BarCrown)
        case failed
    }

    private(set) var crown: CrownState = .loading

    // Bar features (terrace, football, food, live music)
    private(set) var savingFeature: BarFeature?
    var featureError: String?

    // "Plan here"
    private(set) var isLoadingCrews = false
    private(set) var planCrews: [Crew] = []
    private(set) var planningCrew: Crew?
    private(set) var plannedMessage: String?
    var isCrewChoicePresented = false
    var isNoCrewAlertPresented = false
    var planForm: EventFormRequest?
    var isPrimerPresented = false
    var planError: String?

    // "Doesn't serve stout?" (feedback round 5)
    var isReportPresented = false
    var reportNote = ""
    private(set) var isReporting = false
    private(set) var hasReported = false
    var reportError: String?

    private let barService: any BarService
    private let planner: BarPlanner?
    /// Called with the bar after a rating changed its aggregates, so the map can update the pin.
    private let onBarUpdated: (Bar) -> Void
    /// Called with true after you rate the bar, false after you remove your rating (the star on its pin).
    private let onRatingChanged: (UUID, Bool) -> Void
    private var messageTask: Task<Void, Never>?

    init(
        bar: Bar,
        barService: any BarService,
        planner: BarPlanner? = nil,
        onBarUpdated: @escaping (Bar) -> Void = { _ in },
        onRatingChanged: @escaping (UUID, Bool) -> Void = { _, _ in }
    ) {
        self.bar = bar
        self.barService = barService
        self.planner = planner
        self.onBarUpdated = onBarUpdated
        self.onRatingChanged = onRatingChanged
    }

    func load() async {
        async let mine: Void = loadMyRating()
        async let crew: Void = loadHighlights()
        async let photos: Void = loadPhotos()
        async let crown: Void = loadCrown()
        _ = await (mine, crew, photos, crown)
    }

    private func loadCrown() async {
        do {
            crown = try await barService.crown(barId: bar.id).map(CrownState.loaded) ?? .none
        } catch {
            crown = .failed
        }
    }

    /// Apple's street view (free) and Google's photos (capped to the free monthly allowance on the server).
    private func loadPhotos() async {
        async let apple: Void = loadLookAround()
        async let google: Void = loadGooglePhotos()
        _ = await (apple, google)
    }

    private func loadGooglePhotos() async {
        googlePhotos = (try? await barService.googlePhotos(barId: bar.id)) ?? []
        isLoadingGooglePhotos = false
    }

    /// One gallery photo, fetched only when its page comes into view.
    func image(for photo: BarPhoto) async -> UIImage? {
        try? await barService.googlePhoto(photo)
    }

    /// Free Apple Maps data, no API key: the place first (its Look Around view faces the bar), then the scene.
    private func loadLookAround() async {
        place = await Self.findPlace(named: bar.name, near: bar.coordinate)
        let request = place.map { MKLookAroundSceneRequest(mapItem: $0) } ?? MKLookAroundSceneRequest(coordinate: bar.coordinate)
        if let scene = try? await request.scene {
            photo = .loaded(scene)
        } else {
            photo = .none
        }
    }

    /// The closest Apple Maps place with this name within 120 m of the pin.
    private static func findPlace(named name: String, near coordinate: CLLocationCoordinate2D) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 500, longitudinalMeters: 500)
        request.resultTypes = .pointOfInterest
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return nil }
        let pin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return items
            .map { ($0, $0.location.distance(from: pin)) }
            .filter { $0.1 <= 120 }
            .min { $0.1 < $1.1 }?
            .0
    }

    func showPlaceCard() {
        placeCard = place
    }

    /// Yes, no, or back to "not sure". Anyone can answer; the map filters use it.
    func setFeature(_ feature: BarFeature, to value: Bool?) async {
        savingFeature = feature
        defer { savingFeature = nil }
        do {
            apply(try await barService.setFeature(feature, of: bar.id, to: value))
        } catch {
            featureError = error.errorDescription
        }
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
            onRatingChanged(bar.id, true)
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
            onRatingChanged(bar.id, false)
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

    // MARK: Plan here

    /// One crew: straight to the form. Several: pick one first. None: explain.
    func planHere() async {
        guard let planner else { return }
        isLoadingCrews = true
        defer { isLoadingCrews = false }
        do {
            planCrews = try await planner.groups.myCrews()
        } catch {
            planError = error.errorDescription
            return
        }
        switch planCrews.count {
        case 0: isNoCrewAlertPresented = true
        case 1: startPlan(with: planCrews[0])
        default: isCrewChoicePresented = true
        }
    }

    func startPlan(with crew: Crew) {
        planningCrew = crew
        planForm = EventFormRequest(mode: .create(crewId: crew.id, bar: bar))
    }

    /// Sends the report. Claude checks the bar on the web and a founder decides; the bar stays until then.
    func report() async {
        guard !isReporting, !hasReported else { return }
        isReporting = true
        defer { isReporting = false }
        let note = reportNote.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await barService.reportBar(barId: bar.id, note: note.isEmpty ? nil : String(note.prefix(300)))
            hasReported = true
            reportNote = ""
            showPlannedMessage("Thanks. We'll check this bar")
        } catch {
            reportError = error.errorDescription ?? "Try again."
        }
    }

    func planned(_ event: CrewEvent) {
        planForm = nil
        showPlannedMessage("Planned with \(planningCrew?.name ?? "your crew")")
        guard let planner else { return }
        Task {
            await planner.reminders.refreshAuthorization()
            if planner.reminders.shouldShowPrimer {
                isPrimerPresented = true
            } else {
                await planner.reminders.sync(userId: planner.me)
            }
        }
    }

    func primerAllowed() {
        isPrimerPresented = false
        guard let planner else { return }
        Task { await planner.reminders.requestPermission(userId: planner.me) }
    }

    func primerDeclined() {
        isPrimerPresented = false
        planner?.reminders.primerDeclined()
    }

    private func showPlannedMessage(_ message: String) {
        plannedMessage = message
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            plannedMessage = nil
        }
    }
}

/// Name, address and status of a bar, a street-level photo, its features (terrace, football, food, live music), the crew's best splits there,
/// Directions and Plan here.
/// The heart that saves a bar to your favourites. Fills and pops when on.
struct FavoriteButton: View {
    let barId: UUID
    let favorites: BarFavorites

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFavorite = favorites.contains(barId)
        Button {
            Task { await favorites.toggle(barId) }
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.foam)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: reduceMotion ? false : isFavorite)
                .frame(width: Spacing.minTouchTarget, height: Spacing.minTouchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .sensoryFeedback(Haptics.selection, trigger: isFavorite)
        .accessibilityLabel(isFavorite ? "Remove from favourites" : "Add to favourites")
        .alert("Couldn't save that", isPresented: Binding(
            get: { favorites.errorMessage != nil }, set: { if !$0 { favorites.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(favorites.errorMessage ?? "")
        }
    }
}

struct BarDetailSheet: View {
    @State private var model: BarDetailModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppEnvironment.self) private var environment

    init(model: BarDetailModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header

                BarPhotoCard(
                        state: model.photo,
                        googlePhotos: model.googlePhotos,
                        isLoadingGoogle: model.isLoadingGooglePhotos,
                        hasPlace: model.place != nil,
                        loadImage: model.image(for:),
                        onShowPlace: model.showPlaceCard
                    )

                PourRatingCard(
                    average: model.bar.ratingAvg,
                    count: model.bar.ratingCount ?? 0,
                    myRating: model.myRating
                ) { model.isRatePickerPresented = true }

                // Side by side; stacked at accessibility sizes so neither label truncates.
                let actionsLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: Spacing.s))
                    : AnyLayout(HStackLayout(spacing: Spacing.s))
                actionsLayout {
                    PrimaryButton("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: model.openDirections)
                    SecondaryButton("Plan here", systemImage: "calendar.badge.plus", isLoading: model.isLoadingCrews) {
                        Task { await model.planHere() }
                    }
                        // The button's raised fill matches the sheet, so outline it.
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                                .strokeBorder(.foamFaint, lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                }

                BarCrownCard(state: model.crown)

                BarFeaturesCard(bar: model.bar, saving: model.savingFeature) { feature, value in
                    Task { await model.setFeature(feature, to: value) }
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Your crew's best here")
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    highlights
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    if model.bar.isPending {
                        Text("Only you see this bar while we check it. Your splits here count once it's approved.")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                    } else {
                        reportCard
                    }
                    if model.bar.source == .osm {
                        Text("Bar data © OpenStreetMap contributors")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.l)
            .padding(.bottom, Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { await model.load() }
        .task { if !environment.favorites.hasLoaded { await environment.favorites.load() } }
        .sheet(isPresented: $model.isRatePickerPresented) {
            RatePourSheet(model: model)
        }
        .mapItemDetailSheet(item: $model.placeCard)
        .alert("Couldn't save that", isPresented: Binding(get: { model.featureError != nil }, set: { if !$0 { model.featureError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.featureError ?? "")
        }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.photo)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.highlights)
        .overlay(alignment: .top) {
            if let message = model.plannedMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .textStyle(.headline)
                    .foregroundStyle(.stout)
                    .padding(.horizontal, Spacing.m)
                    .frame(minHeight: Spacing.minTouchTarget)
                    .background(Color.moss, in: Capsule())
                    .padding(.top, Spacing.m)
                    .transition(Motion.transition(reduceMotion, .move(edge: .top).combined(with: .opacity)))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.plannedMessage)
        .sensoryFeedback(Haptics.success, trigger: model.plannedMessage) { _, message in message != nil }
        .confirmationDialog("Plan with which crew?", isPresented: $model.isCrewChoicePresented, titleVisibility: .visible) {
            ForEach(model.planCrews) { crew in
                Button("\(crew.emoji) \(crew.name)") { model.startPlan(with: crew) }
            }
        }
        .alert("Plan with a crew", isPresented: $model.isNoCrewAlertPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Plans are made inside a crew. Start one or join one in the Groups tab first.")
        }
        .alert("Couldn't load your crews", isPresented: Binding(get: { model.planError != nil }, set: { if !$0 { model.planError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.planError ?? "")
        }
        .sensoryFeedback(Haptics.error, trigger: model.planError) { _, new in new != nil }
        .sheet(item: $model.planForm) { request in
            EventFormSheet(model: EventFormModel(mode: request.mode, service: environment.events)) { event in
                model.planned(event)
            }
        }
        .sheet(isPresented: $model.isPrimerPresented) {
            ReminderPrimerView(onAllow: model.primerAllowed, onNotNow: model.primerDeclined)
        }
        .alert("No stout on tap here?", isPresented: $model.isReportPresented) {
            TextField("What did you see? (optional)", text: $model.reportNote)
            Button("Report no stout") { Task { await model.report() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only report what you've seen yourself. We'll check \(model.bar.name): if it doesn't pour stout, it comes off the map, along with the splits scanned there. Tips that check out count toward your Scout badge.")
        }
        .alert("Couldn't send your report", isPresented: Binding(get: { model.reportError != nil }, set: { if !$0 { model.reportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.reportError ?? "")
        }
        .sensoryFeedback(Haptics.error, trigger: model.reportError) { _, new in new != nil }
        .presentationDetents([.medium, .large])
        // At medium the map stays usable, so tapping another pin switches bars.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
    }

    /// "No stout?" next to the status badge, visible as soon as the sheet opens (users weed out wrong pins; founders confirm).
    private var reportPill: some View {
        Button {
            model.isReportPresented = true
        } label: {
            HStack(spacing: Spacing.xxs) {
                if model.isReporting {
                    ProgressView().controlSize(.mini).tint(.foam)
                } else {
                    Image(systemName: model.hasReported ? "checkmark" : "flag.fill")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(model.hasReported ? "Reported" : "No stout?")
                    .textStyle(.caption)
            }
            .foregroundStyle(model.hasReported ? Color.moss : Color.foam)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .background(Color.foam.opacity(model.hasReported ? 0 : 0.08), in: Capsule())
            .overlay { Capsule().strokeBorder((model.hasReported ? Color.moss : Color.foamFaint).opacity(0.7), lineWidth: 1) }
            // A full-size touch target around the small pill.
            .frame(minHeight: Spacing.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isReporting || model.hasReported)
        .accessibilityLabel(model.hasReported ? "You reported this bar" : "Report that this bar doesn't serve stout")
    }

    /// The same report at the end of the sheet, explained: what happens, and that it's checked.
    private var reportCard: some View {
        Card {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: model.hasReported ? "checkmark.circle.fill" : "flag.fill")
                    .font(.title3)
                    .foregroundStyle(model.hasReported ? Color.moss : Color.gold)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(model.hasReported ? "Thanks, we'll check it" : "No stout on tap here?")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text(model.hasReported
                         ? "If \(model.bar.name) doesn't pour stout, it comes off the map. You'll hear how it turned out."
                         : "Tell us and we'll check it. Bars without stout come off the map, so everyone's map stays right.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.hasReported {
                        SecondaryButton("Report no stout", systemImage: "flag", isLoading: model.isReporting) {
                            model.isReportPresented = true
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                                .strokeBorder(.foamFaint, lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                        .padding(.top, Spacing.xxs)
                        .accessibilityLabel("Report that this bar doesn't serve stout")
                    }
                }
            }
        }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.hasReported)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(model.bar.name)
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                Spacer(minLength: 0)
                FavoriteButton(barId: model.bar.id, favorites: environment.favorites)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
            }
            if let address = model.bar.address {
                Text(address)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            if let hours = model.bar.openingHours {
                Label(hours, systemImage: "clock")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .accessibilityLabel("Opening hours: \(hours)")
            }
            HStack(spacing: Spacing.xs) {
                BarStatusBadge(status: model.bar.status, isPending: model.bar.isPending)
                if !model.bar.isPending {
                    reportPill
                }
            }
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
            .accessibilityElement()
            .accessibilityLabel("Loading your crew's scores")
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

/// "Serves stout" once that's confirmed (checked by hand, or a scored split here); otherwise a quieter "Not confirmed yet".
struct BarStatusBadge: View {
    let status: BarStatus
    /// Your suggestion, still being checked (feedback round 6).
    var isPending = false

    var body: some View {
        if isPending {
            Label("Waiting for a check by the Splitsy team", systemImage: "clock.fill")
                .textStyle(.caption)
                .foregroundStyle(.gold)
                .padding(.horizontal, Spacing.xs)
                .padding(.vertical, Spacing.xxs)
                .overlay { Capsule().strokeBorder(Color.gold.opacity(0.5), lineWidth: 1) }
                .accessibilityHint("Only you see this bar until it's checked. Your splits here count once it's approved.")
        } else {
            statusLabel
        }
    }

    private var statusLabel: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: status == .confirmed ? "checkmark.seal.fill" : "questionmark.circle")
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(status == .confirmed ? "Serves stout" : "Not confirmed yet")
        }
        .textStyle(.caption)
        .foregroundStyle(status == .confirmed ? Color.moss : Color.foamMuted)
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.xxs)
        .overlay {
            Capsule().strokeBorder(status == .confirmed ? Color.moss.opacity(0.5) : Color.foamMuted.opacity(0.5), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(status == .confirmed ? "" : "Confirmed once someone scores a split here.")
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
                        .lineLimit(2)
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
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("No highlights") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarDetailSheet(model: BarDetailModel(bar: Bar.samples[2], barService: MockBarService()))
        }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Error") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            BarDetailSheet(model: BarDetailModel(bar: Bar.samples[1], barService: MockBarService(failure: .network)))
        }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
