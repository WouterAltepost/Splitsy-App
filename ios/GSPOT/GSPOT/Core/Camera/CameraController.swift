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

/// The back camera: one session, one photo output. All session work runs on a private serial queue,
/// as AVFoundation asks; the main actor only awaits the results.
nonisolated final class CameraController: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()

    private let queue = DispatchQueue(label: "com.altepost.GSPOT.camera")
    private let output = AVCapturePhotoOutput()
    private var isConfigured = false
    /// Only touched on `queue`.
    private var pendingCapture: CheckedContinuation<UIImage, any Error>?

    static var authorization: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    /// Configures the session the first time, then starts it.
    func start() async throws(CameraError) {
        let result: Result<Void, CameraError> = await withCheckedContinuation { continuation in
            queue.async {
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

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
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
