import CoreGraphics
import Foundation
import ImageIO

/// Upright, opaque, 8-bit sRGB pixels (R, G, B, unused; top row first).
/// Every measurement and every returned coordinate lives in this one space.
struct SRGBBitmap: Sendable {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(bytes.count == width * height * 4)
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Applies the EXIF orientation and converts from the image's colour space (e.g. Display P3) to sRGB.
    init(_ image: CGImage, orientation: CGImagePropertyOrientation) throws {
        let size = Orientation.uprightSize(width: image.width, height: image.height, orientation: orientation)
        guard size.width > 0, size.height > 0, let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw FaceScanError.unsupportedImage
        }
        var bytes = [UInt8](repeating: 0, count: size.width * size.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            // noneSkipLast: opaque destination, so translucent sources can't leave premultiplied values behind.
            guard let context = CGContext(
                data: buffer.baseAddress, width: size.width, height: size.height,
                bitsPerComponent: 8, bytesPerRow: size.width * 4, space: sRGB,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            Orientation.draw(image, orientation: orientation, in: context)
            return true
        }
        guard drawn else { throw FaceScanError.unsupportedImage }
        self.init(width: size.width, height: size.height, bytes: bytes)
    }

    @inline(__always)
    func rgb(x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let i = (y * width + x) * 4
        return (bytes[i], bytes[i + 1], bytes[i + 2])
    }

    func makeCGImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: sRGB,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }
}

/// A single-channel mask (0 = absent, 255 = present) covering the whole upright image at its own resolution.
struct GrayMask: Sendable {
    let width: Int
    let height: Int
    let values: [UInt8]

    init(width: Int, height: Int, values: [UInt8]) {
        precondition(values.count == width * height)
        self.width = width
        self.height = height
        self.values = values
    }

    /// Orients a caller-supplied grayscale mask the same way as the photo it belongs to.
    init(_ image: CGImage, orientation: CGImagePropertyOrientation) throws {
        let sw = image.width, sh = image.height
        // Drawing into the mask's own gray space keeps its values unconverted.
        let space = image.colorSpace.flatMap { $0.model == .monochrome ? $0 : nil } ?? CGColorSpaceCreateDeviceGray()
        guard sw > 0, sh > 0 else { throw FaceScanError.unsupportedImage }
        var stored = [UInt8](repeating: 0, count: sw * sh)
        let drawn = stored.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: sw, height: sh,
                bitsPerComponent: 8, bytesPerRow: sw, space: space,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: sw, height: sh))
            return true
        }
        guard drawn else { throw FaceScanError.unsupportedImage }
        // Orientation is applied by index: CoreGraphics gets a few pixels wrong when drawing 8-bit gray
        // rotated or flipped (seen on macOS 27; the RGB path is exact).
        let size = Orientation.uprightSize(width: sw, height: sh, orientation: orientation)
        var values = [UInt8](repeating: 0, count: size.width * size.height)
        for y in 0..<size.height {
            for x in 0..<size.width {
                let s = Orientation.storedPixel(uprightX: x, y: y, storedWidth: sw, storedHeight: sh, orientation: orientation)
                values[y * size.width + x] = stored[s.y * sw + s.x]
            }
        }
        self.init(width: size.width, height: size.height, values: values)
    }

    /// Nearest mask value (0...1) for a pixel centre in an upright image of the given size.
    @inline(__always)
    func value(imageX x: Int, imageY y: Int, imageWidth: Int, imageHeight: Int) -> Double {
        let mx = min(width - 1, Int((Double(x) + 0.5) * Double(width) / Double(imageWidth)))
        let my = min(height - 1, Int((Double(y) + 0.5) * Double(height) / Double(imageHeight)))
        return Double(values[my * width + mx]) / 255
    }
}

enum Orientation {
    static func uprightSize(width: Int, height: Int, orientation: CGImagePropertyOrientation) -> (width: Int, height: Int) {
        switch orientation {
        case .leftMirrored, .right, .rightMirrored, .left: return (height, width)
        default: return (width, height)
        }
    }

    /// The stored pixel shown at upright pixel (x, y), from the EXIF definitions of each orientation.
    static func storedPixel(
        uprightX x: Int, y: Int, storedWidth sw: Int, storedHeight sh: Int, orientation: CGImagePropertyOrientation
    ) -> (x: Int, y: Int) {
        switch orientation {
        case .up: (x, y)
        case .upMirrored: (sw - 1 - x, y)
        case .down: (sw - 1 - x, sh - 1 - y)
        case .downMirrored: (x, sh - 1 - y)
        case .leftMirrored: (y, x)
        case .right: (y, sh - 1 - x)
        case .rightMirrored: (sw - 1 - y, sh - 1 - x)
        case .left: (sw - 1 - y, x)
        }
    }

    /// Draws `image` (stored with the given EXIF orientation) upright, filling `context` exactly.
    static func draw(_ image: CGImage, orientation: CGImagePropertyOrientation, in context: CGContext) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        // Maps CoreGraphics' bottom-left-origin source space onto the upright destination; derived per EXIF case
        // and checked against ImageIO's own orientation handling in OrientationTests.
        let transform: CGAffineTransform
        switch orientation {
        case .up: transform = .identity
        case .upMirrored: transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case .down: transform = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)
        case .downMirrored: transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        case .leftMirrored: transform = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
        case .right: transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
        case .rightMirrored: transform = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case .left: transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
        }
        context.interpolationQuality = .none
        context.concatenate(transform)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
}
