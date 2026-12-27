import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Bounded cover image preparation. User covers are normalized to a single opaque JPEG
/// so library thumbnails, EPUB exports and Kindle conversion share one predictable format.
enum CoverImage {
    static let maximumInputBytes = 32 * 1024 * 1024
    /// Matches the per-image size accepted by native AZW3 conversion.
    static let maximumOutputBytes = 4 * 1024 * 1024
    static let maximumPixelSize = 1600
    private static let maximumDimension = 20_000
    private static let maximumPixels = 50_000_000

    static func normalize(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= maximumInputBytes else {
            throw BookError.invalid("Choose a regular image file smaller than 32 MB.")
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) >= 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            throw BookError.invalid("The selected file is not a supported image.")
        }
        guard width <= maximumDimension, height <= maximumDimension, width * height <= maximumPixels else {
            throw BookError.invalid("The selected image is too large to use as a cover.")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let flattened = flattenOnWhite(image) else {
            throw BookError.invalid("The cover image could not be prepared.")
        }
        for quality in [0.9, 0.8, 0.65, 0.5] {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { break }
            CGImageDestinationAddImage(destination, flattened, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { continue }
            let result = output as Data
            guard result.count > 0, result.count <= maximumOutputBytes, result.starts(with: [0xff, 0xd8, 0xff]) else { continue }
            return result
        }
        throw BookError.invalid("The cover image could not be prepared.")
    }

    static func thumbnailData(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) >= 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maximumDimension, height <= maximumDimension, width * height <= maximumPixels,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 512,
                  kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), output.length > 0 else { return nil }
        return output as Data
    }

    private static func flattenOnWhite(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
