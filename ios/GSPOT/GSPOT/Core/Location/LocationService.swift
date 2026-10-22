import CoreLocation

nonisolated enum LocationPermission: Equatable, Sendable {
    case notDetermined
    case allowed
    case denied
}

/// Location permission now; actual location updates arrive with the map in phase 03.
/// Only ever asks for When In Use, never Always.
protocol LocationService: AnyObject {
    var permission: LocationPermission { get }
    /// Shows the system prompt if the user hasn't answered yet, and returns the answer.
    func requestWhenInUsePermission() async -> LocationPermission
}

final class LiveLocationService: NSObject, LocationService, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var pendingRequests: [CheckedContinuation<LocationPermission, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
    }

    var permission: LocationPermission {
        Self.permission(for: manager.authorizationStatus)
    }

    func requestWhenInUsePermission() async -> LocationPermission {
        guard manager.authorizationStatus == .notDetermined else { return permission }
        return await withCheckedContinuation { continuation in
            pendingRequests.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            // The delegate also fires once right after setup, before the user answers. Wait for a real answer.
            guard status != .notDetermined else { return }
            let answer = Self.permission(for: status)
            let requests = pendingRequests
            pendingRequests.removeAll()
            for request in requests { request.resume(returning: answer) }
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

final class MockLocationService: LocationService {
    var permission: LocationPermission
    private let answer: LocationPermission

    init(permission: LocationPermission = .notDetermined, answer: LocationPermission = .allowed) {
        self.permission = permission
        self.answer = answer
    }

    func requestWhenInUsePermission() async -> LocationPermission {
        try? await Task.sleep(for: .milliseconds(300))
        permission = answer
        return answer
    }
}
