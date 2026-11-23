import AVFoundation
import CoreLocation
import UIKit

/// Where the user says they are. Sent as `bar_id`; the server decides `at_bar` from the distance.
enum BarChoice: Equatable {
    case locating
    case bar(Bar)
    case notAtBar

    var bar: Bar? {
        if case .bar(let bar) = self { bar } else { nil }
    }
}

/// The scanner's state machine: `idle → capturing → preview → uploading → analysing → result | rejected | failed`.
/// `primer` and `cameraDenied` come before `idle` when the camera isn't allowed yet.
@Observable @MainActor
final class ScanModel {
    enum Phase: Equatable {
        case starting
        case primer
        case cameraDenied
        case idle
        case capturing
        case preview
        case uploading
        case analysing
        case result(Scan, ScanDisplay?)
        case rejected(Scan)
        case failed(ScanServiceError)

        /// Phases that have a photo, so the screen behind it gets the blurred backdrop.
        var hasPhoto: Bool {
            switch self {
            case .preview, .uploading, .analysing, .result, .rejected, .failed: true
            default: false
            }
        }

        /// Phases that show the bare photo behind their controls. Analysing and result draw their own.
        var showsPlainPhoto: Bool {
            switch self {
            case .preview, .rejected, .failed: true
            default: false
            }
        }
    }

    /// One photo on its way to a score. Survives a failure, so Retry reuses the same id.
    private struct Attempt {
        let clientScanId = UUID()
        let image: UIImage
        /// Camera, or a library photo with its capture date (phase 11: only photos from the last 12 hours).
        var origin: PhotoOrigin = .camera
        /// A small copy for the blurred full-screen backdrop; blurring the full photo would be wasteful.
        let backdrop: UIImage?
        var jpeg: Data?
        var photoPath: String?

        init(image: UIImage, origin: PhotoOrigin = .camera) {
            self.image = image
            self.origin = origin
            self.backdrop = image.preparingThumbnail(of: CGSize(width: 240, height: 320))
        }
    }

    private(set) var phase: Phase = .starting
    private(set) var barChoice: BarChoice = .locating
    /// Kept in `LocalStore` too (feedback round 7): the Scan tab builds a fresh scanner after every visit.
    private(set) var cooldownUntil: Date? {
        didSet { store.scanCooldownUntil = cooldownUntil }
    }
    private(set) var isNightlyLimitReached = false
    /// The month's scoring budget is used up until this time (the 1st of next month).
    private(set) var scoringPausedUntil: Date?
    private(set) var cameraUnavailable = false
    /// The feed is running. The viewfinder is on screen before this (Scan opens instantly); the feed fades in
    /// and the shutter wakes up once it's true.
    private(set) var isCameraLive = false
    private(set) var captureError: String?
    private(set) var shutterCount = 0
    /// Where the glass is in the current photo, for the analysing animation. Found on-device; cosmetic only.
    private(set) var pintBox = PintLocator.fallback
    var isBarPickerPresented = false
    /// The one-time "put the G in the box" tip before the first scan (phase 11).
    private(set) var isGuideTipVisible: Bool
    /// The crews you're in, for "Counts for" on the result (phase 11). Shown with 2 or more.
    private(set) var myCrews: [Crew] = []
    /// The crew the latest scored split counts for; nil = all my crews.
    private(set) var resultCrew: UUID?
    private(set) var isSavingCrew = false
    private(set) var crewError: String?

    let camera: CameraController
    let barService: any BarService
    private let scans: any ScanService
    private let location: any LocationService
    private let store: LocalStore
    private let groups: (any GroupService)?
    private let userId: UUID
    private var attempt: Attempt?
    private(set) var lastLocation: CLLocation?

    /// How far the scanner looks for known bars.
    static let nearbyRadiusM: Double = 150

    init(
        scans: any ScanService,
        bars: any BarService,
        location: any LocationService,
        store: LocalStore,
        userId: UUID,
        camera: CameraController = CameraController(),
        groups: (any GroupService)? = nil
    ) {
        self.scans = scans
        self.barService = bars
        self.location = location
        self.store = store
        self.groups = groups
        self.isGuideTipVisible = !store.hasSeenScanGuideTip
        self.userId = userId
        // Known straight away, so "Next scan in …" shows instead of the shutter before the preflight answers.
        if let until = store.scanCooldownUntil, until > .now { self.cooldownUntil = until }
        self.camera = camera
        // With the camera allowed, the viewfinder is the first thing drawn: no spinner on the way in.
        if CameraController.authorization == .authorized { phase = .idle }
    }

    var photo: UIImage? { attempt?.image }
    var photoBackdrop: UIImage? { attempt?.backdrop ?? attempt?.image }

    func isCoolingDown(at date: Date) -> Bool {
        if let cooldownUntil { cooldownUntil > date } else { false }
    }

    // MARK: Lifecycle

    private(set) var hasStarted = false

    /// The scanner came on screen: the first time it starts everything, after that only the feed.
    func appear() async {
        if hasStarted {
            await resume()
        } else {
            await start()
        }
    }

    func start() async {
        hasStarted = true
        switch CameraController.authorization {
        case .authorized:
            await enterIdle()
        case .notDetermined:
            if store.hasSeenCameraPrimer {
                await requestCamera()
            } else {
                phase = .primer
            }
        default:
            phase = .cameraDenied
        }
        async let allowance: Void = refreshAllowance()
        async let bar: Void = locateBar()
        async let crews: Void = loadCrews()
        _ = await (allowance, bar, crews)
    }

    private func loadCrews() async {
        guard let groups, let crews = try? await groups.myCrews() else { return }
        myCrews = crews
    }

    func dismissGuideTip() {
        store.hasSeenScanGuideTip = true
        isGuideTipVisible = false
    }

    /// "Counts for" on the result: one crew, or nil for all my crews. Saved at once; reverts on failure.
    func chooseCrew(_ crewId: UUID?) async {
        guard case .result(let scan, _) = phase, crewId != resultCrew, !isSavingCrew else { return }
        let previous = resultCrew
        resultCrew = crewId
        crewError = nil
        isSavingCrew = true
        defer { isSavingCrew = false }
        do throws(ScanServiceError) {
            try await scans.setCrew(scanId: scan.id, groupId: crewId)
        } catch {
            resultCrew = previous
            crewError = "Couldn't change that. Try again from the split later."
        }
    }

    /// The scanner went away: the feed stops a few seconds later, unless the user comes straight back.
    func stop() {
        camera.stop()
        isCameraLive = false
    }

    /// Back on the Scan tab with the same scanner (a scan was still being scored, or the debug screen):
    /// the feed starts again if the viewfinder is showing.
    func resume() async {
        guard [.idle, .capturing].contains(phase), !isCameraLive else { return }
        await enterIdle()
        await refreshAllowance()
    }

    /// From the primer's button.
    func requestCamera() async {
        store.hasSeenCameraPrimer = true
        if await CameraController.requestAccess() {
            await enterIdle()
        } else {
            phase = .cameraDenied
        }
    }

    private func enterIdle() async {
        phase = .idle
        do throws(CameraError) {
            try await camera.start()
            cameraUnavailable = false
            isCameraLive = true
        } catch .denied {
            phase = .cameraDenied
        } catch {
            cameraUnavailable = true
        }
    }

    private func refreshAllowance() async {
        guard let allowance = try? await scans.allowance() else { return }
        cooldownUntil = allowance.cooldownUntil
        isNightlyLimitReached = allowance.attemptsLeft == 0
        scoringPausedUntil = allowance.scoringPausedUntil
    }

    func isScoringPaused(at date: Date) -> Bool {
        if let scoringPausedUntil { scoringPausedUntil > date } else { false }
    }

    /// Picks the nearest known bar within 150 m; otherwise "Not at a bar" until the user picks one.
    func locateBar() async {
        guard let fix = await location.currentLocation() else {
            barChoice = .notAtBar
            return
        }
        lastLocation = fix
        let nearest = try? await barService.nearestBars(
            lat: fix.coordinate.latitude, lng: fix.coordinate.longitude, radiusM: Self.nearbyRadiusM, maxResults: 1
        )
        // Don't overwrite a choice the user made while this was loading.
        guard barChoice == .locating else { return }
        barChoice = nearest?.first.map { .bar($0.bar) } ?? .notAtBar
    }

    func choose(_ choice: BarChoice) {
        barChoice = choice
        isBarPickerPresented = false
    }

    // MARK: Capture

    func shutter() async {
        guard phase == .idle, isCameraLive, !isCoolingDown(at: .now), !isNightlyLimitReached,
              !isScoringPaused(at: .now) else { return }
        captureError = nil
        phase = .capturing
        shutterCount += 1
        do throws(CameraError) {
            let image = try await camera.capturePhoto()
            attempt = Attempt(image: image)
            phase = .preview
            await locatePint(in: image)
        } catch {
            captureError = error.errorDescription
            phase = .idle
        }
    }

    /// A photo from the library instead of the camera (every build). Works without camera access.
    /// Phase 11: only a photo taken in the last 12 hours, with its capture date; anything else stays on the phone.
    func usePickedPhoto(_ picked: PickedPhoto.ScanPick) {
        guard [.idle, .primer, .cameraDenied].contains(phase), !isScoringPaused(at: .now) else { return }
        guard !isCoolingDown(at: .now), !isNightlyLimitReached else { return }
        guard let takenAt = picked.takenAt, PickedPhoto.isRecent(takenAt, now: .now) else {
            captureError = PickedPhoto.tooOldMessage
            return
        }
        captureError = nil
        let image = picked.image
        attempt = Attempt(image: image, origin: .library(takenAt: takenAt))
        phase = .preview
        Task { await locatePint(in: image) }
    }

    /// Runs while the preview is on screen, so the box is ready by the time analysing starts.
    private func locatePint(in image: UIImage) async {
        pintBox = PintLocator.fallback
        let box = await PintLocator.locate(in: image)
        guard attempt?.image === image else { return }
        pintBox = box
    }

    func retake() async {
        attempt = nil
        await enterIdle()
    }

    // MARK: Upload and score

    func use() async {
        guard phase == .preview || isFailed else { return }
        await submit()
    }

    /// From the failed screen: same `client_scan_id`, same photo; re-uploads only if the upload never finished.
    func retry() async {
        guard isFailed else { return }
        await submit()
    }

    private var isFailed: Bool {
        if case .failed = phase { true } else { false }
    }

    private func submit() async {
        guard var current = attempt else { return }
        phase = .uploading
        do throws(ScanServiceError) {
            if current.jpeg == nil {
                current.jpeg = try await scans.prepareJPEG(current.image)
            }
            if current.photoPath == nil, let jpeg = current.jpeg {
                current.photoPath = try await scans.upload(jpeg, clientScanId: current.clientScanId, userId: userId)
            }
            attempt = current
            guard let photoPath = current.photoPath else { return }

            phase = .analysing
            // A fresh fix where possible: the server checks the distance to the bar with it.
            let fix = await location.currentLocation() ?? lastLocation
            let request = ScoreRequest(
                clientScanId: current.clientScanId,
                photoPath: photoPath,
                barId: barChoice.bar?.id,
                lat: fix?.coordinate.latitude,
                lng: fix?.coordinate.longitude,
                timezone: TimeZone.current.identifier,
                origin: current.origin
            )
            switch try await scans.score(request) {
            case .scored(let scan, let display, let until):
                cooldownUntil = until
                resultCrew = scan.countsForGroup
                crewError = nil
                phase = .result(scan, display)
            case .rejected(let scan):
                phase = .rejected(scan)
            case .limited(let until, let isNightly):
                cooldownUntil = isNightly ? nil : until
                isNightlyLimitReached = isNightly
                attempt = nil
                await enterIdle()
            case .paused(let until):
                scoringPausedUntil = until
                attempt = nil
                await enterIdle()
            }
        } catch {
            attempt = current
            phase = .failed(error)
        }
    }
}
