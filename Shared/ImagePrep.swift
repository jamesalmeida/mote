import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Gets a picture ready to send: small enough to upload quickly and for a
/// model to read cheaply, upright, and always JPEG.
///
/// Done with ImageIO rather than by loading a full `UIImage`, because the
/// share extension has little memory and a camera photo is 48 megapixels.
enum ImagePrep {
    /// Longest edge, in pixels. Models gain nothing from more.
    static let longestEdge = 1_568

    /// A JPEG of the image in `data`, or nil if it isn't an image.
    static func jpeg(from data: Data, longestEdge: Int = ImagePrep.longestEdge, quality: Double = 0.8) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return jpeg(from: source, longestEdge: longestEdge, quality: quality)
    }

    /// The same, straight from a file, without reading the whole file into memory first.
    static func jpeg(fromFileAt url: URL, longestEdge: Int = ImagePrep.longestEdge, quality: Double = 0.8) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return jpeg(from: source, longestEdge: longestEdge, quality: quality)
    }

    private static func jpeg(from source: CGImageSource, longestEdge: Int, quality: Double) -> Data? {
        let options: [CFString: Any] = [
            // Decodes at the reduced size, and applies the camera's rotation.
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
