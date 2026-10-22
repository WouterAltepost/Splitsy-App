import CoreLocation
import Observation

nonisolated enum LocationPermission: Equatable, Sendable {
    case notDetermined
    case allowed
    case denied
}

/// Location permission, a one-off fix and live updates while a screen needs them.
/// Only ever asks for When In Use, never Always. Implementations are `@Observable`,
/// so a view that reads `permission` updates when the user changes it in Settings.
protocol LocationService: AnyObject {
    var permission: LocationPermission { get }
    /// Shows the system prompt if the user hasn't answered yet, and returns the answer.
    func requestWhenInUsePermission() async -> LocationPermission
    /// A recent fix, or `nil` without permission or when none arrives within a few seconds.
    func currentLocation() async -> CLLocation?
    /// Fixes as the user moves. Stops when the consuming task is cancelled.
    func locationUpdates() -> AsyncStream<CLLocation>
}

@Observable
final class LiveLocationService: NSObject, LocationService, CLLocationManagerDelegate {
    private(set) var permission: LocationPermission = .notDetermined

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var pendingRequests: [CheckedContinuation<LocationPermission, Never>] = []

    /// How long `currentLocation()` waits for a first fix.
    private static let fixTimeout: Duration = .seconds(8)
    /// A cached fix younger than this is good enough for `currentLocation()`.
    private static let maxFixAge: TimeInterval = 60

    override init() {
        super.init()
        permission = Self.permission(for: manager.authorizationStatus)
        manager.delegate = self
    }

    func requestWhenInUsePermission() async -> LocationPermission {
        guard manager.authorizationStatus == .notDetermined else { return permission }
        return await withCheckedContinuation { continuation in
            pendingRequests.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    func currentLocation() async -> CLLocation? {
        guard permission == .allowed else { return nil }
        if let cached = manager.location, -cached.timestamp.timeIntervalSinceNow < Self.maxFixAge {
            return cached
        }
        return await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask { await Self.firstFix() }
            group.addTask {
                try? await Task.sleep(for: Self.fixTimeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    func locationUpdates() -> AsyncStream<CLLocation> {
        AsyncStream { continuation in
            let task = Task {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location { continuation.yield(location) }
                    }
                } catch {}
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private nonisolated static func firstFix() async -> CLLocation? {
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location { return location }
                if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
            }
        } catch {}
        return nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            permission = Self.permission(for: status)
            // The delegate also fires once right after setup, before the user answers. Wait for a real answer.
            guard status != .notDetermined else { return }
            let requests = pendingRequests
            pendingRequests.removeAll()
            for request in requests { request.resume(returning: permission) }
        }
    }

    private nonisolated static func permission(for status: CLAuthorizationStatus) -> LocationPermission {
        switch status {
        case .notDetermined: .notDetermined
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        default: .denied
        }
    }
}

/// For previews and tests. Sits at `location` (central Amsterdam by default) once allowed.
@Observable
final class MockLocationService: LocationService {
    var permission: LocationPermission
    var location: CLLocation?
    @ObservationIgnored private let answer: LocationPermission

    init(
        permission: LocationPermission = .notDetermined,
        answer: LocationPermission = .allowed,
        location: CLLocation? = CLLocation(latitude: Bar.defaultCenter.latitude, longitude: Bar.defaultCenter.longitude)
    ) {
        self.permission = permission
        self.answer = answer
        self.location = location
    }

    func requestWhenInUsePermission() async -> LocationPermission {
        try? await Task.sleep(for: .milliseconds(300))
        permission = answer
        return answer
    }

    func currentLocation() async -> CLLocation? {
        permission == .allowed ? location : nil
    }

    func locationUpdates() -> AsyncStream<CLLocation> {
        let location = permission == .allowed ? location : nil
        return AsyncStream { continuation in
            if let location { continuation.yield(location) }
        }
    }
}
