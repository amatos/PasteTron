import Foundation
import ImageIO

/// A small version of an image, for the history list.
nonisolated struct Thumbnail: Sendable {
    static let maximumPixelSize = 480

    let image: CGImage
    /// The size of the full image, as displayed.
    let width: Int
    let height: Int

    /// Runs off the main thread, because large images take a while to read.
    @concurrent static func make(from data: Data) async -> Thumbnail? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        // Cameras store portrait photos sideways, with an orientation from 5 to 8.
        let isSideways = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return Thumbnail(image: image, width: isSideways ? height : width, height: isSideways ? width : height)
    }
}
