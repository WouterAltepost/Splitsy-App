import AVFoundation
import SwiftUI

/// The live camera feed, filling its frame. Shows the camera's one preview view (see `CameraController`), so
/// nothing is attached to the session while the Scan tab opens.
struct CameraPreview: UIViewRepresentable {
    let camera: CameraController

    func makeUIView(context: Context) -> PreviewView {
        let view = camera.previewView
        view.removeFromSuperview()
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var previewLayer: AVCaptureVideoPreviewLayer {
            // `layerClass` above guarantees the type.
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
