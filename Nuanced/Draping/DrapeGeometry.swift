import FaceScan
import SwiftUI

/// Where the drape and jewellery sit, estimated from the scan's regions, in image pixels (top-left
/// origin). FaceScan's chin region is a skin patch above the jaw, so the chin's edge is estimated
/// below it. Missing regions fall back step by step; with none at all everything is a centred default.
nonisolated struct DrapeAnchors: Equatable, Sendable {
    let imageSize: CGSize
    /// The face's vertical midline.
    let centerX: CGFloat
    /// The top of the head: the hair when it was measured, otherwise estimated above the forehead.
    let headTop: CGFloat
    /// The estimated bottom of the chin, where the drape tucks under.
    let chinBottom: CGFloat
    /// The face's scale: the distance between the pupils.
    let unit: CGFloat
    /// Where earrings hang, on the viewer's left and right.
    let leftEarlobe: CGPoint
    let rightEarlobe: CGPoint
    /// The face, for keeping sparkles and glow off it.
    let faceBox: CGRect
    /// `true` when no face region was found and everything is a default.
    let isDefault: Bool

    /// Tuned on FaceScan's fixture portraits (deep and fair skin): chin bottom 0.18 units below the
    /// chin patch, earlobes 0.35 units outside the cheek patches, two-thirds of the way from eyes to lips.
    init(result: FaceScanResult) {
        let size = CGSize(width: max(result.imageWidth, 1), height: max(result.imageHeight, 1))
        imageSize = size
        func box(_ kinds: RegionKind...) -> CGRect? {
            let points = result.regions.filter { kinds.contains($0.kind) }.flatMap(\.outline)
            guard let first = points.first else { return nil }
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        let forehead = box(.forehead), chin = box(.chin), lips = box(.upperLip, .lowerLip), hair = box(.hair)
        let leftCheek = box(.leftCheek), rightCheek = box(.rightCheek)
        let irises = [box(.leftIris), box(.rightIris)].compactMap { $0 }
        isDefault = forehead == nil && chin == nil && lips == nil && irises.isEmpty && leftCheek == nil && rightCheek == nil

        let measuredUnit: CGFloat? = if result.face.interPupilDistance > 1 {
            CGFloat(result.face.interPupilDistance)
        } else if irises.count == 2 {
            abs(irises[1].midX - irises[0].midX)
        } else if let leftCheek, let rightCheek {
            (rightCheek.midX - leftCheek.midX) / 1.25
        } else {
            nil
        }
        let unit = max(measuredUnit ?? size.width * 0.17, 1)
        self.unit = unit

        let midlines = [forehead?.midX, lips?.midX, chin?.midX, irises.count == 2 ? (irises[0].midX + irises[1].midX) / 2 : nil]
            .compactMap { $0 }
        let centerX = midlines.isEmpty ? size.width / 2 : midlines.reduce(0, +) / CGFloat(midlines.count)
        self.centerX = centerX

        let eyeY: CGFloat = if !irises.isEmpty {
            irises.map(\.midY).reduce(0, +) / CGFloat(irises.count)
        } else if let forehead {
            forehead.maxY + 0.6 * unit
        } else {
            size.height * 0.4
        }
        let chinBottom: CGFloat = if let chin {
            chin.maxY + 0.18 * unit
        } else if let lips {
            lips.maxY + 0.6 * unit
        } else {
            eyeY + 1.8 * unit
        }
        self.chinBottom = chinBottom
        headTop = max(0, hair?.minY ?? forehead.map { $0.minY - 0.75 * unit } ?? eyeY - 1.6 * unit)

        let lobeY = lips.map { eyeY + 0.68 * ($0.midY - eyeY) } ?? eyeY + 0.75 * unit
        let left = (leftCheek?.minX ?? centerX - 1.05 * unit) - 0.35 * unit
        let right = (rightCheek?.maxX ?? centerX + 1.05 * unit) + 0.35 * unit
        leftEarlobe = CGPoint(x: left, y: lobeY)
        rightEarlobe = CGPoint(x: right, y: lobeY)
        faceBox = CGRect(x: left + 0.1 * unit, y: headTop, width: max(right - left - 0.2 * unit, unit), height: max(chinBottom - headTop, unit))
    }
}

/// The drape scene in view points: where the photo is drawn and where the drape, jewellery and
/// sparkles go. Built once per view size; drawing only reads it.
nonisolated struct DrapeLayout: Equatable, Sendable {
    let viewSize: CGSize
    /// Where the whole photo is drawn.
    let imageFrame: CGRect
    /// View points per image pixel.
    let scale: CGFloat
    let centerX: CGFloat
    let chinY: CGFloat
    /// The face's scale (distance between the pupils) in points.
    let unit: CGFloat
    let leftEarlobe: CGPoint
    let rightEarlobe: CGPoint
    let faceBox: CGRect
    /// The drape's top edge, left to right, past both sides of the view.
    let topEdge: [CGPoint]

    /// The drape's top edge relative to the chin, in face units: (across from the midline, down from
    /// the chin). A soft U tucked under the chin, rising gently at the sides of the neck, then falling
    /// over the shoulders like a salon cape.
    static let edgeProfile: [(x: CGFloat, y: CGFloat)] = [
        (0, 0.2), (0.45, 0.16), (0.85, 0.1), (1.25, 0.24), (1.75, 0.52), (2.6, 0.85), (3.6, 1.05),
    ]

    /// Fits the head and the top of the drape inside `insets`, filling the view where that only
    /// enlarges the face a little (like `FaceProjection`). The photo always spans the view's width,
    /// so no empty band shows beside it.
    init(anchors: DrapeAnchors, viewSize: CGSize, insets: EdgeInsets) {
        self.viewSize = viewSize
        let visible = CGRect(
            x: insets.leading, y: insets.top,
            width: max(1, viewSize.width - insets.leading - insets.trailing),
            height: max(1, viewSize.height - insets.top - insets.bottom)
        )
        let u = anchors.unit
        let spanTop = anchors.headTop - 0.15 * u
        let spanBottom = anchors.chinBottom + 1.3 * u
        let fit = min(visible.height / max(spanBottom - spanTop, 1), visible.width / (3.8 * u))
        let image = anchors.imageSize
        let cover = max(viewSize.width / image.width, viewSize.height / image.height)
        let scale = max(fit, min(cover, fit * 1.15), viewSize.width / image.width)
        self.scale = scale

        let drawn = CGSize(width: image.width * scale, height: image.height * scale)
        var origin = CGPoint(x: visible.midX - anchors.centerX * scale, y: visible.midY - (spanTop + spanBottom) / 2 * scale)
        if drawn.width >= viewSize.width - 0.5 { origin.x = min(0, max(viewSize.width - drawn.width, origin.x)) }
        // No empty band above the photo; below it the drape covers the view anyway.
        origin.y = min(origin.y, 0)
        imageFrame = CGRect(origin: origin, size: drawn)

        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
        centerX = origin.x + anchors.centerX * scale
        chinY = origin.y + anchors.chinBottom * scale
        unit = u * scale
        leftEarlobe = point(anchors.leftEarlobe)
        rightEarlobe = point(anchors.rightEarlobe)
        let faceOrigin = point(anchors.faceBox.origin)
        faceBox = CGRect(origin: faceOrigin, size: CGSize(width: anchors.faceBox.width * scale, height: anchors.faceBox.height * scale))
        topEdge = Self.edge(centerX: centerX, chinY: chinY, unit: unit, width: viewSize.width)
    }

    /// The profile mirrored about the midline and extended flat past both sides of the view, then
    /// smoothed (Catmull-Rom) into a dense polyline.
    private static func edge(centerX: CGFloat, chinY: CGFloat, unit: CGFloat, width: CGFloat) -> [CGPoint] {
        let half = edgeProfile.map { CGPoint(x: $0.x * unit, y: chinY + $0.y * unit) }
        var keys = half.reversed().map { CGPoint(x: centerX - $0.x, y: $0.y) } + half.dropFirst().map { CGPoint(x: centerX + $0.x, y: $0.y) }
        let reach = max(centerX - keys[0].x, keys[keys.count - 1].x - centerX)
        let margin: CGFloat = 120
        if let first = keys.first, first.x > -margin {
            keys.insert(CGPoint(x: -margin - reach * 0.2, y: first.y + 0.15 * unit), at: 0)
        }
        if let last = keys.last, last.x < width + margin {
            keys.append(CGPoint(x: width + margin + reach * 0.2, y: last.y + 0.15 * unit))
        }
        var points: [CGPoint] = []
        for i in 0..<(keys.count - 1) {
            let p0 = keys[max(i - 1, 0)], p1 = keys[i], p2 = keys[i + 1], p3 = keys[min(i + 2, keys.count - 1)]
            for step in 0..<10 {
                let t = CGFloat(step) / 10, t2 = t * t, t3 = t2 * t
                func axis(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
                }
                points.append(CGPoint(x: axis(p0.x, p1.x, p2.x, p3.x), y: axis(p0.y, p1.y, p2.y, p3.y)))
            }
        }
        points.append(keys[keys.count - 1])
        return points
    }

    /// The drape: the top edge, then down past the bottom of the view.
    var outline: Path {
        var path = Path()
        guard let first = topEdge.first, let last = topEdge.last else { return path }
        let bottom = viewSize.height + 200
        path.move(to: CGPoint(x: first.x, y: bottom))
        // One line at a time: `addLines` would start a new subpath and drop the bottom-left corner.
        for point in topEdge { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: last.x, y: bottom))
        path.closeSubpath()
        return path
    }

    /// The top edge's height at `x`.
    func edgeY(at x: CGFloat) -> CGFloat {
        guard let first = topEdge.first, let last = topEdge.last else { return chinY }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for (a, b) in zip(topEdge, topEdge.dropFirst()) where x >= a.x && x <= b.x {
            let t = b.x > a.x ? (x - a.x) / (b.x - a.x) : 0
            return a.y + (b.y - a.y) * t
        }
        return last.y
    }

    /// The bottom of the neckline's U: the stack fans out from here.
    var neckPoint: CGPoint { CGPoint(x: centerX, y: edgeY(at: centerX)) }

    /// Where a hand would lift the top drape: where its edge leaves the view on that side.
    func corner(_ side: ClothSide) -> CGPoint {
        let x: CGFloat = side == .trailing ? viewSize.width : 0
        return CGPoint(x: x, y: edgeY(at: x))
    }

    /// A chain lying on the drape just below the neckline, and where its pendant hangs.
    var necklace: (chain: Path, pendant: CGPoint) {
        let start = CGPoint(x: centerX - 0.62 * unit, y: chinY + 0.12 * unit)
        let end = CGPoint(x: centerX + 0.62 * unit, y: chinY + 0.12 * unit)
        let control = CGPoint(x: centerX, y: chinY + 0.95 * unit)
        var chain = Path()
        chain.move(to: start)
        chain.addQuadCurve(to: end, control: control)
        return (chain, CGPoint(x: centerX, y: (start.y + control.y) / 2))
    }
}

/// Which side a drape is lifted from. Pulling from the trailing corner sweeps it off to the leading
/// side, and the other way round.
nonisolated enum ClothSide: String, Codable, Sendable {
    case leading, trailing

    var opposite: ClothSide { self == .leading ? .trailing : .leading }
}
