import CoreMotion
import Foundation

/// How upright the phone is, from the motion sensor. The scanner uses it so every pint is photographed straight
/// on, from the side, never from above: the same angle every time makes the split easier to measure.
/// Device motion needs no permission prompt. On a Simulator there's no sensor and `reading` stays nil.
@Observable @MainActor
final class DeviceLevel {
    /// Gravity along the screen's sideways axis (`roll`) and through the screen (`pitch`), each about -1...1.
    /// Both are 0 when the phone stands upright in portrait. Positive pitch: the top leans away (camera looks down).
    struct Reading: Equatable, Sendable {
        var roll: Double
        var pitch: Double

        static let upright = Reading(roll: 0, pitch: 0)
    }

    private(set) var reading: Reading?
    /// True while the phone is within the tolerance. Uses two thresholds so it doesn't flicker at the edge.
    private(set) var isLevel = false

    /// Becomes level within about 4°, stops being level past about 6°.
    static let enterTolerance = sin(4 * Double.pi / 180)
    static let exitTolerance = sin(6 * Double.pi / 180)
    /// Share of each new sample in the smoothed reading; lower is calmer.
    private static let smoothing = 0.25

    private let manager = CMMotionManager()

    /// A fixed reading, for previews and debug screenshots. Doesn't touch the sensor.
    init(fixed: Reading? = nil) {
        if let fixed { apply(fixed, smoothed: false) }
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            let sample = Reading(roll: gravity.x, pitch: -gravity.z)
            MainActor.assumeIsolated { self?.apply(sample, smoothed: true) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        reading = nil
        isLevel = false
    }

    private func apply(_ sample: Reading, smoothed: Bool) {
        var next = sample
        if smoothed, let reading {
            let k = Self.smoothing
            next = Reading(roll: reading.roll + (sample.roll - reading.roll) * k, pitch: reading.pitch + (sample.pitch - reading.pitch) * k)
        }
        reading = next
        let offset = max(abs(next.roll), abs(next.pitch))
        if isLevel {
            if offset > Self.exitTolerance { isLevel = false }
        } else if offset < Self.enterTolerance {
            isLevel = true
        }
    }
}
