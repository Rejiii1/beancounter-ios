import Foundation
import ImageIO
import UIKit

enum ImageTools {
    struct Encoded {
        var photo: Data
        var thumbnail: Data
    }

    /// Re-encodes any picked or imported image as a JPEG without decoding the
    /// full bitmap first. Metadata (EXIF, GPS) is dropped on the way.
    static func encode(_ data: Data) -> Encoded? {
        guard data.count <= Limits.photoInputBytes,
              let photo = jpeg(data, maxPixels: Limits.photoPixels, quality: 0.8),
              let thumb = jpeg(data, maxPixels: Limits.thumbPixels, quality: 0.7) else { return nil }
        return Encoded(photo: photo, thumbnail: thumb)
    }

    /// Same as `encode`, off the main thread so picking a big photo doesn't stall the UI.
    static func encodeInBackground(_ data: Data) async -> Encoded? {
        await Task.detached(priority: .userInitiated) { ImageTools.encode(data) }.value
    }

    static func jpeg(_ data: Data, maxPixels: Int, quality: CGFloat) -> Data? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, opts),
              CGImageSourceGetCount(src) > 0 else { return nil }
        let thumbOpts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: quality)
    }
}
