import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Renders a scan onto its photo: region outlines over the face, and a panel of swatches and values.
public enum FaceScanAnnotator {
    /// - Parameters:
    ///   - image: The same photo that was scanned (or a resized copy; regions are scaled to fit).
    ///   - orientation: Its EXIF orientation, as passed to `scan`.
    public static func annotate(
        _ image: CGImage, orientation: CGImagePropertyOrientation = .up, result: FaceScanResult
    ) throws -> CGImage {
        let bitmap = try SRGBBitmap(image, orientation: orientation)
        guard let photo = bitmap.makeCGImage(), let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw FaceScanError.unsupportedImage
        }
        let width = Double(bitmap.width), height = Double(bitmap.height)
        let scale = Point2(width / Double(max(result.imageWidth, 1)), height / Double(max(result.imageHeight, 1)))
        let fontSize = max(11, height / 64)
        let rows = panelRows(result)
        let rowHeight = fontSize * 1.6
        let panelWidth = (fontSize * 31).rounded()
        let canvasWidth = Int(width + panelWidth)
        let canvasHeight = Int(max(height, rowHeight * Double(rows.count + 2)))
        guard let ctx = CGContext(
            data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { throw FaceScanError.unsupportedImage }

        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        ctx.draw(photo, in: CGRect(x: 0, y: Double(canvasHeight) - height, width: width, height: height))
        // From here on, y points down like the region coordinates.
        ctx.translateBy(x: 0, y: CGFloat(canvasHeight))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)

        let excluded = Set(result.skin?.regions.filter { !$0.isIncluded }.map(\.region) ?? [])
        let lineWidth = max(1.5, width / 400)
        for region in result.regions {
            let color = strokeColor(region.kind)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(lineWidth)
            ctx.setLineDash(phase: 0, lengths: excluded.contains(region.kind) ? [lineWidth * 3, lineWidth * 3] : [])
            for (index, polygon) in ([region.outline] + region.holes).enumerated() {
                guard let first = polygon.first else { continue }
                if index > 0 { ctx.setLineDash(phase: 0, lengths: [lineWidth, lineWidth * 2]) }
                ctx.move(to: scaled(first, scale))
                for p in polygon.dropFirst() { ctx.addLine(to: scaled(p, scale)) }
                ctx.closePath()
                ctx.strokePath()
            }
        }
        ctx.setLineDash(phase: 0, lengths: [])

        let font = CTFontCreateWithName("Menlo" as CFString, fontSize, nil)
        let left = width + fontSize
        let swatch = fontSize * 1.2
        for (i, row) in rows.enumerated() {
            let top = rowHeight * Double(i + 1)
            var x = left + row.indent * fontSize * 1.5
            if let lab = row.swatch {
                let c = lab.sRGBComponents
                ctx.setFillColor(CGColor(srgbRed: clamp(c.red), green: clamp(c.green), blue: clamp(c.blue), alpha: 1))
                let rect = CGRect(x: x, y: top - swatch * 0.85, width: swatch, height: swatch)
                ctx.fill(rect)
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.6))
                ctx.setLineWidth(1)
                ctx.stroke(rect)
                x += swatch + fontSize * 0.5
            }
            draw(row.text, at: CGPoint(x: x, y: top), font: font, color: row.color, in: ctx)
        }

        guard let output = ctx.makeImage() else { throw FaceScanError.unsupportedImage }
        return output
    }

    private struct Row {
        var text: String
        var swatch: LabColor?
        var indent: Double = 0
        var color: CGColor = CGColor(srgbRed: 0.92, green: 0.92, blue: 0.92, alpha: 1)
    }

    private static func panelRows(_ result: FaceScanResult) -> [Row] {
        func describe(_ reading: ColorReading) -> String {
            String(format: "%@ L%5.1f a%5.1f b%5.1f n=%d ±%.1f",
                   reading.hex, reading.lab.l, reading.lab.a, reading.lab.b, reading.sampleCount, reading.spread)
        }
        func reading(_ title: String, _ value: ColorReading?, kind: RegionKind?, indent: Double = 0, note: String = "") -> Row {
            let color = kind.map(strokeColor) ?? CGColor(srgbRed: 0.92, green: 0.92, blue: 0.92, alpha: 1)
            guard let value else { return Row(text: "\(title): not measured", indent: indent, color: color) }
            return Row(text: "\(title) \(describe(value))\(note)", swatch: value.lab, indent: indent, color: color)
        }
        var rows: [Row] = []
        rows.append(reading("Skin", result.skin?.combined, kind: nil))
        for region in result.skin?.regions ?? [] {
            rows.append(reading(name(region.region), region.reading, kind: region.region, indent: 1,
                                note: region.isIncluded ? "" : " (dropped)"))
        }
        rows.append(reading("Upper lip", result.lips?.upper, kind: .upperLip))
        rows.append(reading("Lower lip", result.lips?.lower, kind: .lowerLip))
        if let lips = result.lips {
            let d = lips.difference
            rows.append(Row(text: String(format: "Two-tone %@: dL %.1f, hue %+.0f°, redness %+.3f",
                                         lips.isTwoTone ? "YES" : "no", d.lightness, d.hueShift, d.rednessDrop), indent: 1))
        }
        rows.append(reading("Iris", result.eyes?.iris, kind: nil))
        rows.append(reading("left", result.eyes?.left, kind: .leftIris, indent: 1))
        rows.append(reading("right", result.eyes?.right, kind: .rightIris, indent: 1))
        rows.append(reading("Eye white", result.eyeWhite, kind: .leftEyeWhite))
        rows.append(reading("Hair", result.hair?.color, kind: .hair,
                            note: result.hair.map { $0.source == .estimate ? " (estimate)" : " (mask)" } ?? ""))
        rows.append(Row(text: "Issues: " + (result.issues.isEmpty ? "none" : "")))
        rows += result.issues.map { Row(text: $0.rawValue, indent: 1) }
        return rows
    }

    private static func name(_ kind: RegionKind) -> String {
        switch kind {
        case .leftCheek: "left cheek"
        case .rightCheek: "right cheek"
        case .forehead: "forehead"
        case .chin: "chin"
        case .upperLip: "upper lip"
        case .lowerLip: "lower lip"
        case .leftIris: "left iris"
        case .rightIris: "right iris"
        case .leftEyeWhite: "left eye white"
        case .rightEyeWhite: "right eye white"
        case .hair: "hair"
        case .leftUnderEye: "left under-eye"
        case .rightUnderEye: "right under-eye"
        case .aboveLip: "above lip"
        case .leftMouthCorner: "left mouth corner"
        case .rightMouthCorner: "right mouth corner"
        case .belowLip: "below lip"
        case .leftLowerCheek: "left lower cheek"
        case .rightLowerCheek: "right lower cheek"
        }
    }

    private static func strokeColor(_ kind: RegionKind) -> CGColor {
        let (r, g, b): (Double, Double, Double) = switch kind {
        case .leftCheek, .rightCheek: (1.0, 0.85, 0.1)
        case .forehead: (0.2, 0.9, 1.0)
        case .chin: (1.0, 0.55, 0.1)
        case .upperLip: (1.0, 0.2, 0.9)
        case .lowerLip: (0.3, 1.0, 0.3)
        case .leftIris, .rightIris: (1.0, 0.25, 0.25)
        case .leftEyeWhite, .rightEyeWhite: (0.55, 0.7, 1.0)
        case .hair: (0.75, 1.0, 0.2)
        case .leftUnderEye, .rightUnderEye: (0.7, 0.5, 1.0)
        case .aboveLip, .leftMouthCorner, .rightMouthCorner, .belowLip: (0.1, 0.8, 0.7)
        case .leftLowerCheek, .rightLowerCheek: (0.6, 0.6, 0.6)
        }
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func draw(_ text: String, at point: CGPoint, font: CTFont, color: CGColor, in ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }

    private static func scaled(_ p: CGPoint, _ s: Point2) -> CGPoint { CGPoint(x: p.x * s.x, y: p.y * s.y) }

    private static func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
}
