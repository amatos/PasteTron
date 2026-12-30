import Foundation
import ImageIO

/// A small version of an image, for the history list and for iCloud.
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

    /// Previews must fit in a record next to the other content.
    static let maximumPreviewSize = 100_000

    /// The image as HEIC, which keeps transparency. Detailed images lose quality first, then pixels.
    @concurrent func preview() async -> Data? {
        for pixelSize in [Self.maximumPixelSize, Self.maximumPixelSize / 2, Self.maximumPixelSize / 4] {
            for quality in [0.7, 0.3] {
                guard let data = heic(pixelSize: pixelSize, quality: quality) else { return nil }
                if data.count <= Self.maximumPreviewSize { return data }
            }
        }
        return nil
    }

    private func heic(pixelSize: Int, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.heic" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            // A larger value than the image has would enlarge it.
            kCGImageDestinationImageMaxPixelSize: min(pixelSize, max(image.width, image.height)),
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
