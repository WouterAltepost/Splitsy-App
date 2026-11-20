import ImageIO
import PhotosUI
import SwiftUI

/// Photos from the library: profile and crew photos, and (since 12 Nov 2026) the scanner's library button.
enum PickedPhoto {
    /// `nil` when the item can't be read as an image.
    static func image(from item: PhotosPickerItem) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return UIImage(data: data)
    }

    /// A library photo for the scanner, with the date it was taken (phase 11).
    struct ScanPick {
        let image: UIImage
        /// From the photo's EXIF (`DateTimeOriginal`), nil when the file doesn't say (screenshots, downloads).
        let takenAt: Date?
    }

    /// A library photo may be at most this old (mirrors `MAX_LIBRARY_PHOTO_AGE_HOURS` in score-scan's config.ts).
    static let maxAge: TimeInterval = 12 * 3600
    /// Phone clocks drift a little; a date further in the future than this is refused (as on the server).
    static let clockSkew: TimeInterval = 10 * 60
    static let tooOldMessage = "Use a photo taken in the last 12 hours."

    static func isRecent(_ takenAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(takenAt)
        return age <= maxAge && -age <= clockSkew
    }

    /// The original file (not a converted copy, so its metadata is intact) and its capture date.
    static func scanPhoto(from item: PhotosPickerItem) async -> ScanPick? {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            return nil
        }
        return ScanPick(image: image, takenAt: captureDate(of: data))
    }

    /// EXIF `DateTimeOriginal` with `OffsetTimeOriginal` when present, otherwise read in the phone's time zone.
    /// The date comes from the file, so this stops casual cheating, not a determined cheater (docs/SPEC.md 4.3).
    nonisolated static func captureDate(of data: Data, timeZone: TimeZone = .current) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String else {
            return nil
        }
        let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
        return parseExifDate(original, offset: offset, timeZone: timeZone)
    }

    /// "2026:11:20 21:15:04" plus an optional "+01:00".
    nonisolated static func parseExifDate(_ value: String, offset: String?, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset, !offset.isEmpty {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            return formatter.date(from: value + offset)
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.timeZone = timeZone
        return formatter.date(from: value)
    }
}
