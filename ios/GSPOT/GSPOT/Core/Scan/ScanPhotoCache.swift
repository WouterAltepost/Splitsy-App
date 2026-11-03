import Foundation
import ImageIO
import UIKit

/// Scan photos, cached by storage key. Photos never change once uploaded (clients can't overwrite them),
/// so a photo is downloaded once and kept on disk; signed URLs, which expire, are only used to fetch it.
/// Downloading, reading and decoding all happen off the main thread, and images are decoded at the size
/// they're shown, so scrolling a grid of thumbnails never decodes a full-size JPEG on the main thread.
nonisolated final class ScanPhotoCache: @unchecked Sendable {
    static let shared = ScanPhotoCache()
    /// Profile and crew photos (`PhotoService`). Their keys never change content either.
    static let photos = ScanPhotoCache(directoryName: "Photos")

    /// Thumbnails in grids and lists.
    static let thumbnailPixels: CGFloat = 480
    /// The scan detail photo: the full upload size.
    static let fullPixels: CGFloat = 1600

    /// Files on disk older than this are removed at launch; they're fetched again when needed.
    private static let diskLifetime: TimeInterval = 30 * 24 * 3_600

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    private let session: URLSession

    init(directoryName: String = "ScanPhotos", session: URLSession = .shared) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appending(path: directoryName, directoryHint: .isDirectory)
        self.session = session
        memory.totalCostLimit = 64 * 1_024 * 1_024
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Task.detached(priority: .background) { [directory] in Self.prune(directory) }
    }

    /// The photo for `key`, decoded to at most `maxPixelSize` on the long edge.
    /// `url` is only called when the photo isn't on disk yet.
    @concurrent
    func image(forKey key: String, maxPixelSize: CGFloat, url: @Sendable () async throws -> URL) async throws -> UIImage {
        let memoryKey = "\(key)@\(Int(maxPixelSize))" as NSString
        if let cached = memory.object(forKey: memoryKey) { return cached }

        let file = fileURL(for: key)
        let data: Data
        if let stored = try? Data(contentsOf: file) {
            data = stored
        } else {
            let (downloaded, response) = try await session.data(from: try await url())
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try? downloaded.write(to: file, options: .atomic)
            data = downloaded
        }

        guard let image = Self.decode(data, maxPixelSize: maxPixelSize) else { throw URLError(.cannotDecodeContentData) }
        memory.setObject(image, forKey: memoryKey, cost: image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
        return image
    }

    /// On sign-out and account deletion: the next account on this phone starts empty.
    func removeAll() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func fileURL(for key: String) -> URL {
        directory.appending(path: key.replacingOccurrences(of: "/", with: "_"), directoryHint: .notDirectory)
    }

    /// ImageIO's thumbnailing decodes straight to the target size, with the orientation applied.
    private static func decode(_ data: Data, maxPixelSize: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private static func prune(_ directory: URL) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date.now.addingTimeInterval(-diskLifetime)
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff { try? manager.removeItem(at: file) }
        }
    }
}
