import AVFoundation
import UIKit

nonisolated enum CameraError: LocalizedError, Equatable {
    /// No back camera (the Simulator, for one).
    case unavailable
    case denied
    case captureFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "There's no camera on this device."
        case .denied: "Camera access is off for Splitsy."
        case .captureFailed: "The photo didn't come through. Try again."
        }
    }
}

/// The back camera: one session, one photo output, shared by every visit to the Scan tab (it lives on
/// `AppEnvironment`). All session work runs on a private serial queue, as AVFoundation asks; the main actor
/// only awaits the results.
///
/// Opening the Scan tab has to feel instant (feedback round 5), so:
/// - `prepare()` configures the session ahead of time, off the main thread, and attaches the one preview view
///   then. Attaching a preview to a session that's mid-configuration blocks the main thread on the session's
///   lock, which is what made the tab bar's glass stutter on the way to Scan.
/// - `stop(after:)` keeps the session running a few seconds after leaving the tab, so coming straight back
///   shows the feed with no start-up at all.
nonisolated final class CameraController: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()

    /// How long the camera keeps running after the scanner goes away.
    static let stopDelay: Duration = .seconds(4)

    private let queue = DispatchQueue(label: "com.altepost.GSPOT.camera")
    private let output = AVCapturePhotoOutput()
    /// Only touched on `queue`.
    private var isConfigured = false
    /// Only touched on `queue`.
    private var pendingCapture: CheckedContinuation<UIImage, any Error>?
    /// Bumped by every start and stop, so a delayed stop that's been overtaken does nothing. Only touched on `queue`.
    private var generation = 0

    /// The live feed. One view for the session's whole life, reused by every scanner; created on the main actor.
    @MainActor private var preview: CameraPreview.PreviewView?

    @MainActor
    var previewView: CameraPreview.PreviewView {
        if let preview { return preview }
        let view = CameraPreview.PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        view.previewLayer.session = session
        preview = view
        return view
    }

    static var authorization: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    /// Configures the session (when the camera is allowed) and attaches the preview, without starting it.
    /// Called once the signed-in app is on screen, so the first visit to Scan only has to start the feed.
    @MainActor
    func prepare() async {
        guard Self.authorization == .authorized else { return }
        let configured: Bool = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: (try? self.configureIfNeeded()) != nil) }
        }
        if configured { _ = previewView }
    }

    /// Configures the session the first time, then starts it. Cancels a delayed stop.
    func start() async throws(CameraError) {
        let result: Result<Void, CameraError> = await withCheckedContinuation { continuation in
            queue.async {
                self.generation += 1
                do {
                    try self.configureIfNeeded()
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume(returning: .success(()))
                } catch let error as CameraError {
                    continuation.resume(returning: .failure(error))
                } catch {
                    continuation.resume(returning: .failure(.unavailable))
                }
            }
        }
        try result.get()
    }

    /// Stops the feed, by default after `stopDelay`; a `start()` in the meantime keeps it running.
    func stop(after delay: Duration = CameraController.stopDelay) {
        queue.async {
            self.generation += 1
            let stopping = self.generation
            let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
            self.queue.asyncAfter(deadline: .now() + seconds) {
                guard self.generation == stopping, self.session.isRunning else { return }
                self.session.stopRunning()
            }
        }
    }

    func capturePhoto() async throws(CameraError) -> UIImage {
        do {
            return try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard self.isConfigured, self.pendingCapture == nil else {
                        continuation.resume(throwing: CameraError.captureFailed)
                        return
                    }
                    self.pendingCapture = continuation
                    let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                    settings.photoQualityPrioritization = .balanced
                    if let connection = self.output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                        connection.videoRotationAngle = 90 // the app is portrait-only
                    }
                    self.output.capturePhoto(with: settings, delegate: self)
                }
            }
        } catch {
            throw .captureFailed
        }
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        guard Self.authorization == .authorized else { throw CameraError.denied }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            throw CameraError.unavailable
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CameraError.unavailable }
        session.addInput(input)
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .balanced
        isConfigured = true
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async {
            let continuation = self.pendingCapture
            self.pendingCapture = nil
            if let data, let image = UIImage(data: data) {
                continuation?.resume(returning: image)
            } else {
                continuation?.resume(throwing: CameraError.captureFailed)
            }
        }
    }
}
