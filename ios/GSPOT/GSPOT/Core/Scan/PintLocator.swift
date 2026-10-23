import UIKit
import Vision

/// Finds roughly where the glass is in a photo, on-device, so the analysing animation can frame it.
/// Purely cosmetic: the server measures the photo independently, and nothing here affects the score.
nonisolated enum PintLocator {
    /// Used when Vision finds nothing convincing: a glass-shaped box in the middle, like the capture guide.
    static let fallback = CGRect(x: 0.27, y: 0.12, width: 0.46, height: 0.76)

    /// Boxes smaller than this share of the photo are probably a detail, not the glass.
    private static let minimumArea: CGFloat = 0.04

    /// The most prominent object, normalized 0...1 with the origin at the top left (SwiftUI's convention).
    /// Returns `fallback` when nothing usable is found.
    @concurrent
    static func locate(in image: UIImage) async -> CGRect {
        guard let cgImage = image.cgImage else { return fallback }
        let request = VNGenerateObjectnessBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))
        do {
            try handler.perform([request])
        } catch {
            return fallback
        }
        let boxes = (request.results?.first?.salientObjects ?? []).map(\.boundingBox)
        guard let largest = boxes.max(by: { $0.width * $0.height < $1.width * $1.height }),
              largest.width * largest.height >= minimumArea else {
            return fallback
        }
        // Vision's origin is bottom left; flip it, then give the glass a little breathing room.
        let flipped = CGRect(x: largest.minX, y: 1 - largest.maxY, width: largest.width, height: largest.height)
        return flipped.insetBy(dx: -0.05, dy: -0.03).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}

private extension CGImagePropertyOrientation {
    nonisolated init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
