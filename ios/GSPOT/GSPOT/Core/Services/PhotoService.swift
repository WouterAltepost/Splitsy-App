import Foundation
import Supabase
import UIKit

/// The two photo buckets besides scans. Keys are "<folder uuid>/<uuid>.jpg"; a new upload always gets a new name.
nonisolated enum PhotoBucket: String, Sendable {
    /// Folder: the user's id. Square, shown in circles.
    case avatars
    /// Folder: the crew's id. Wide, shown across the top of the crew page.
    case crewPhotos = "crew-photos"

    /// The long edge of an upload.
    var maxLongEdge: CGFloat {
        switch self {
        case .avatars: 640
        case .crewPhotos: 1600
        }
    }

    /// Avatars are cropped to a square in the middle; crew photos keep their shape.
    var cropsToSquare: Bool { self == .avatars }
}

nonisolated enum PhotoServiceError: LocalizedError, Equatable {
    case badImage
    case network
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .badImage: "That photo couldn't be read. Try another one."
        case .network: "You're offline. Check your connection and try again."
        case .unknown(let message): message
        }
    }
}

/// Profile and crew photos: upload, and load for display with a disk cache.
protocol PhotoService: AnyObject {
    func image(bucket: PhotoBucket, path: String, maxPixelSize: CGFloat) async throws(PhotoServiceError) -> UIImage
    /// Resizes (and for avatars, crops) the photo, uploads it into `folder` and returns its key.
    func upload(_ image: UIImage, to bucket: PhotoBucket, folder: UUID) async throws(PhotoServiceError) -> String
    /// Best effort: an old photo left behind only costs storage.
    func remove(bucket: PhotoBucket, path: String) async
}

/// Shared by the live and mock services; never on the main actor.
nonisolated enum PhotoJPEG {
    static let quality: CGFloat = 0.82

    @concurrent
    static func render(_ image: UIImage, for bucket: PhotoBucket) async throws(PhotoServiceError) -> Data {
        let size = image.size
        guard size.width > 0, size.height > 0 else { throw .badImage }
        // The part of the photo to keep, in points of `image`.
        var crop = CGRect(origin: .zero, size: size)
        if bucket.cropsToSquare {
            let side = min(size.width, size.height)
            crop = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        }
        let scale = min(1, bucket.maxLongEdge / max(crop.width, crop.height))
        let target = CGSize(width: (crop.width * scale).rounded(), height: (crop.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // Drawing through a renderer bakes in the orientation.
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(
                x: -crop.minX * scale, y: -crop.minY * scale, width: size.width * scale, height: size.height * scale
            ))
        }
        guard let data = rendered.jpegData(compressionQuality: quality) else { throw .badImage }
        return data
    }

    static func key(folder: UUID) -> String {
        "\(folder.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
    }
}

final class LivePhotoService: PhotoService {
    private let client: SupabaseClient
    private let cache: ScanPhotoCache

    private static let signedURLLifetime = 3_600

    init(client: SupabaseClient, cache: ScanPhotoCache = .photos) {
        self.client = client
        self.cache = cache
    }

    func image(bucket: PhotoBucket, path: String, maxPixelSize: CGFloat) async throws(PhotoServiceError) -> UIImage {
        let storage = client.storage.from(bucket.rawValue)
        do {
            return try await cache.image(forKey: "\(bucket.rawValue)/\(path)", maxPixelSize: maxPixelSize) {
                try await storage.createSignedURL(path: path, expiresIn: Self.signedURLLifetime)
            }
        } catch {
            throw Self.map(error)
        }
    }

    func upload(_ image: UIImage, to bucket: PhotoBucket, folder: UUID) async throws(PhotoServiceError) -> String {
        let jpeg = try await PhotoJPEG.render(image, for: bucket)
        let key = PhotoJPEG.key(folder: folder)
        do {
            try await client.storage.from(bucket.rawValue).upload(
                key, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: false)
            )
            return key
        } catch {
            throw Self.map(error)
        }
    }

    func remove(bucket: PhotoBucket, path: String) async {
        _ = try? await client.storage.from(bucket.rawValue).remove(paths: [path])
    }

    private static func map(_ error: any Error) -> PhotoServiceError {
        if error is URLError { return .network }
        if let error = error as? PhotoServiceError { return error }
        if let storage = error as? StorageError { return .unknown(storage.message) }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. Any key shows a soft placeholder photo; uploads are kept in memory.
final class MockPhotoService: PhotoService {
    var latency: Duration
    var failure: PhotoServiceError?
    private var uploads: [String: UIImage] = [:]

    init(latency: Duration = .milliseconds(300), failure: PhotoServiceError? = nil) {
        self.latency = latency
        self.failure = failure
    }

    func image(bucket: PhotoBucket, path: String, maxPixelSize: CGFloat) async throws(PhotoServiceError) -> UIImage {
        try await simulate()
        if let uploaded = uploads[path] { return uploaded }
        return Self.placeholder(seed: path, wide: bucket == .crewPhotos)
    }

    func upload(_ image: UIImage, to bucket: PhotoBucket, folder: UUID) async throws(PhotoServiceError) -> String {
        try await simulate()
        let key = PhotoJPEG.key(folder: folder)
        uploads[key] = image
        return key
    }

    func remove(bucket: PhotoBucket, path: String) async {
        uploads[path] = nil
    }

    private func simulate() async throws(PhotoServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }

    /// A warm two-tone gradient that stands in for a real photo.
    static func placeholder(seed: String, wide: Bool) -> UIImage {
        let hues: [(UIColor, UIColor)] = [
            (UIColor(red: 0.45, green: 0.30, blue: 0.18, alpha: 1), UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1)),
            (UIColor(red: 0.30, green: 0.36, blue: 0.42, alpha: 1), UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)),
            (UIColor(red: 0.52, green: 0.42, blue: 0.24, alpha: 1), UIColor(red: 0.16, green: 0.10, blue: 0.05, alpha: 1)),
        ]
        let pair = hues[seed.utf8.reduce(0) { $0 + Int($1) } % hues.count]
        let size = wide ? CGSize(width: 900, height: 600) : CGSize(width: 300, height: 300)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [pair.0.cgColor, pair.1.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: []
                )
            }
        }
    }
}
