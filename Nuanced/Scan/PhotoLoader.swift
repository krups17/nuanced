import CoreGraphics
import Foundation
import ImageIO

/// Turns photo file data (from the library or the camera) into the one upright image that is both
/// scanned and displayed, so the measured regions line up with what's on screen.
nonisolated enum PhotoLoader {
    enum LoadError: Error, Equatable {
        case unreadable
    }

    /// Plenty for colour sampling, and keeps 48 MP photos from being scanned at full size.
    static let maxPixelSize = 2048

    @concurrent
    static func load(_ data: Data) async throws -> CGImage {
        try decode(data)
    }

    /// Applies the EXIF orientation and downsizes so the longest side is at most `maxPixelSize`.
    static func decode(_ data: Data, maxPixelSize: Int = maxPixelSize) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw LoadError.unreadable
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw LoadError.unreadable
        }
        return image
    }
}
