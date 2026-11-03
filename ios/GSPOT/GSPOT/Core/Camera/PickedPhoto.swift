import PhotosUI
import SwiftUI

/// Profile and crew photos come from the photo library (scans stay camera-only).
enum PickedPhoto {
    /// `nil` when the item can't be read as an image.
    static func image(from item: PhotosPickerItem) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return UIImage(data: data)
    }
}
