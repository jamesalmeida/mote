import PhotosUI
import SwiftUI

/// A photo the person chose to send: the shrunk JPEG that will be uploaded,
/// and a small picture of it to show while they write the message.
struct PickedPhoto: Identifiable {
    let id = UUID()
    let jpeg: Data
    let preview: UIImage

    /// How many can go with one message; the server enforces the same number.
    static let most = 4

    /// Reads what the photo picker handed over. Nil if it couldn't be read as an image.
    static func load(_ item: PhotosPickerItem) async -> PickedPhoto? {
        guard let original = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await make(from: original)
    }

    /// From a photo just taken with the camera.
    static func make(from image: UIImage) async -> PickedPhoto? {
        // Encoded first so the shrinking can also turn it upright.
        guard let original = image.jpegData(compressionQuality: 0.9) else { return nil }
        return await make(from: original)
    }

    private static func make(from original: Data) async -> PickedPhoto? {
        await Task.detached(priority: .userInitiated) {
            guard let jpeg = ImagePrep.jpeg(from: original),
                  let small = ImagePrep.jpeg(from: jpeg, longestEdge: 240),
                  let preview = UIImage(data: small)
            else { return nil }
            return PickedPhoto(jpeg: jpeg, preview: preview)
        }.value
    }
}
