import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Nuanced

struct PhotoLoaderTests {
    /// A JPEG of `width` × `height` stored pixels, tagged with an EXIF orientation.
    private func jpeg(width: Int, height: Int, orientation: CGImagePropertyOrientation = .up) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 0.6, green: 0.4, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func appliesTheExifOrientation() throws {
        // Stored landscape, tagged "rotate 90° to display": the result must be upright portrait, so
        // the scan's regions and the displayed photo share one coordinate space.
        let image = try PhotoLoader.decode(jpeg(width: 400, height: 300, orientation: .right))
        #expect(image.width == 300)
        #expect(image.height == 400)
    }

    @Test func keepsUprightPhotosAsTheyAre() throws {
        let image = try PhotoLoader.decode(jpeg(width: 400, height: 300))
        #expect(image.width == 400)
        #expect(image.height == 300)
    }

    @Test func downsizesLargePhotos() throws {
        let image = try PhotoLoader.decode(jpeg(width: 3000, height: 1500), maxPixelSize: 1024)
        #expect(image.width == 1024)
        #expect(image.height == 512)
    }

    @Test func rejectsDataThatIsNotAPhoto() {
        #expect(throws: PhotoLoader.LoadError.unreadable) {
            try PhotoLoader.decode(Data("not a photo".utf8))
        }
        #expect(throws: PhotoLoader.LoadError.unreadable) {
            try PhotoLoader.decode(Data())
        }
    }
}
