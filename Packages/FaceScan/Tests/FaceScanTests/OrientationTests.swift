import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FaceScan

@Suite struct OrientationTests {
    static let all: [CGImagePropertyOrientation] = [.up, .upMirrored, .down, .downMirrored, .leftMirrored, .right, .rightMirrored, .left]

    /// A small non-square image where every pixel is distinct, so any flip or transpose shows.
    static let upright: SRGBBitmap = {
        let w = 5, h = 3
        let image = makeImage(width: w, height: h) { x, y in RGB(UInt8(x * 50), UInt8(y * 100), UInt8(10 + x + y * w)) }
        return try! SRGBBitmap(image, orientation: .up)
    }()

    @Test(arguments: all)
    func normalisingUndoesEachOrientation(_ orientation: CGImagePropertyOrientation) throws {
        let stored = storedImage(fromUpright: Self.upright, orientation: orientation)
        let normalised = try SRGBBitmap(stored, orientation: orientation)
        #expect(normalised.width == Self.upright.width && normalised.height == Self.upright.height)
        #expect(normalised.bytes == Self.upright.bytes)
    }

    /// Checks the test's own EXIF table against ImageIO, which applies orientation when asked to.
    @Test(arguments: all)
    func storedImagesMatchImageIOsReadingOfTheTag(_ orientation: CGImagePropertyOrientation) throws {
        let stored = storedImage(fromUpright: Self.upright, orientation: orientation)
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, stored, [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let source = try #require(CGImageSourceCreateWithData(data, nil))
        let options = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(Self.upright.width, Self.upright.height),
        ] as CFDictionary
        let applied = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, options))
        #expect(try SRGBBitmap(applied, orientation: .up).bytes == Self.upright.bytes)
    }

    @Test(arguments: all)
    func masksAreOrientedLikeThePhoto(_ orientation: CGImagePropertyOrientation) throws {
        let stored = try #require(grayCopy(of: storedImage(fromUpright: Self.upright, orientation: orientation)))
        let upright = try #require(Self.upright.makeCGImage())
        let uprightGray = try #require(grayCopy(of: upright))
        let expected = try GrayMask(uprightGray, orientation: .up)
        let mask = try GrayMask(stored, orientation: orientation)
        #expect(mask.width == expected.width && mask.height == expected.height)
        #expect(mask.values == expected.values)
        #expect(Set(expected.values).count == expected.values.count, "test image should have distinct gray levels")
    }

    @Test func displayP3IsConvertedToSRGB() throws {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let image = makeImage(width: 4, height: 4, space: p3) { _, _ in RGB(204, 115, 89) }
        let bitmap = try SRGBBitmap(image, orientation: .up)
        // Expected from the published P3 and sRGB matrices (computed outside CoreGraphics).
        let p = bitmap.pixel(1, 1)
        #expect(abs(Int(p.r) - 218) <= 2 && abs(Int(p.g) - 109) <= 2 && abs(Int(p.b) - 82) <= 2, "got \(p)")
    }

    @Test func translucentPixelsBecomeOpaque() throws {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5))
        ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let bitmap = try SRGBBitmap(ctx.makeImage()!, orientation: .up)
        // Composited over black once, never left premultiplied.
        let p = bitmap.pixel(0, 0)
        #expect(p.g == 0 && p.b == 0 && abs(Int(p.r) - 128) <= 1, "got \(p)")
    }

    private func grayCopy(of image: CGImage) -> CGImage? {
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx?.makeImage()
    }
}
