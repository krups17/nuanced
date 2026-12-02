import Foundation

/// Face landmarks in upright image pixels (top-left origin). Built from Vision, or by hand in tests.
/// Left/right labels may be in either order; the layout re-derives them from the face-aligned frame.
struct FaceLandmarks: Sendable, Equatable {
    var leftPupil: Point2
    var rightPupil: Point2
    var leftEye: [Point2]
    var rightEye: [Point2]
    var leftBrow: [Point2]
    var rightBrow: [Point2]
    var nose: [Point2]
    var outerLips: [Point2]
    var innerLips: [Point2]
    var faceContour: [Point2]
}

struct EyeLayout: Sendable {
    var pupil: Point2
    var opening: [Point2]
    /// Opening height / width in the face frame.
    var openness: Double
    var iris: RegionShape
    var white: RegionShape
}

struct FaceLayout: Sendable {
    var frame: FaceFrame
    /// Left cheek, right cheek, forehead, chin.
    var skin: [RegionShape]
    var upperLip: RegionShape?
    var lowerLip: RegionShape?
    /// Viewer's left eye first.
    var eyes: [EyeLayout]
    var hair: RegionShape
    var pigmentation = PigmentationLayout()

    var allShapes: [RegionShape] {
        skin + [upperLip, lowerLip].compactMap { $0 } + eyes.flatMap { [$0.iris, $0.white] } + [hair]
            + pigmentation.shapes
    }
}

struct UnderEyeLayout: Sendable {
    var band: RegionShape
    /// The half of the band further from the lid.
    var farHalf: RegionShape
    /// Strips across the band's thickness, nearest the lid first.
    var rows: [RegionShape]
}

/// Top and bottom thirds of one cheek ellipse.
struct CheekThirds: Sendable {
    var top: RegionShape
    var bottom: RegionShape
}

/// Pigmentation sites, their reference patches and the face measurements their checks need.
struct PigmentationLayout: Sendable {
    var leftUnderEye: UnderEyeLayout?
    var rightUnderEye: UnderEyeLayout?
    var aboveLip: RegionShape?
    var leftMouthCorner: RegionShape?
    var rightMouthCorner: RegionShape?
    var belowLip: RegionShape?
    var leftLowerCheek: RegionShape?
    var rightLowerCheek: RegionShape?
    /// Left cheek, then right.
    var cheekThirds: [CheekThirds] = []
    /// Across the nose bridge between the inner eye corners, where a glasses frame sits.
    var noseBridge: RegionShape?
    /// Inner lip opening height over mouth width.
    var lipOpening: Double?
    /// Mouth width in pupil distances.
    var mouthWidth: Double?
    /// How far the mouth corners sit above the middle of the lip opening, over mouth width.
    var cornerLift: Double?

    /// In `RegionKind` order.
    var shapes: [RegionShape] {
        [leftUnderEye?.band, rightUnderEye?.band, aboveLip, leftMouthCorner, rightMouthCorner, belowLip,
         leftLowerCheek, rightLowerCheek].compactMap { $0 }
    }
}

/// Region geometry in face-frame units (1 = inter-pupil distance). Placement only, not thresholds.
enum RegionLayout {
    // Cheeks sit below the lower eyelid (avoiding under-eye darkening), outside the nose wings and
    // the smile fold, and above the mouth corners.
    static let cheekCenterX = 0.60
    static let cheekRadiusX = 0.16
    static let cheekCenterFromEyeToMouth = 0.47
    static let cheekRadiusYFromEyeToMouth = 0.17
    static let foreheadGapAboveBrows = 0.28
    static let foreheadRadii = Point2(0.30, 0.14)
    static let chinCenterFromLipToJaw = 0.52
    static let chinRadiusX = 0.22
    static let chinRadiusYFromLipToJaw = 0.20
    /// Lip bands skip the corners and keep to the middle of each lip's thickness, measured from the
    /// outer edge, away from the vermilion border and the line where the lips meet. They stop further
    /// from the inner edge because Vision's inner contour often sits on the teeth in a smile.
    static let lipCornerMargin = 0.15
    static let lipBand = (from: 0.22, to: 0.65)
    static let lipSteps = 16
    /// Average iris diameter (11.7 mm) over average inter-pupil distance (63 mm), halved.
    static let irisRadius = 0.093
    static let irisRing = (inner: 0.40, outer: 0.85)
    static let eyeWhiteExclusion = 1.15
    /// Hair band: an arc over the head, measured from the top of the brows.
    static let skullRadii = Point2(1.05, 1.25)
    static let hairBand = (inner: 0.80, outer: 1.12)
    static let hairArcDegrees = (from: 15.0, to: 165.0)
    /// Under-eye band: along the eye from the inner corner (0) to the outer (1), skipping the inner
    /// corner (darker on everyone) and the crow's-feet end; across, below Vision's lower-lid line,
    /// clear of the lashes (0.07 is about 4 mm at a 63 mm pupil distance) and of the cheek patch.
    static let underEyeSpan = (from: 0.30, to: 0.70)
    static let underEyeBand = (from: 0.07, to: 0.19)
    static let underEyeSteps = 8
    static let underEyeRows = 6
    static let underEyeGapAboveCheek = 0.02
    static let underEyeMinThickness = 0.05
    /// Mouth sites keep this far from Vision's outer lip line, which runs inside a full lower lip.
    static let lipClearance = 0.08
    static let mouthBandCornerMargin = 0.08
    static let mouthBandSteps = 12
    static let aboveLipHeight = 0.12
    static let noseClearance = 0.03
    /// The philtrum, where the nose tip's shadow lands, is left out of the band above the lip.
    static let philtrumHalfWidth = 0.12
    static let belowLipHeight = 0.10
    static let chinClearance = 0.02
    /// Mouth-corner patches: outward and downward from each corner, starting `lipClearance` outside it.
    static let mouthCornerOffset = Point2(0.145, 0.05)
    static let mouthCornerRadii = Point2(0.065, 0.095)
    /// Lower-cheek patches beside the mouth, outside the smile fold, kept off the jaw line.
    static let lowerCheekOffset = Point2(0.28, -0.03)
    static let lowerCheekRadii = Point2(0.07, 0.09)
    static let jawClearance = 0.05
    /// Nose-bridge strip between the inner eye corners.
    static let bridgeInset = 0.03
    static let bridgeHalfHeight = 0.05

    static func make(_ landmarks: FaceLandmarks, imageWidth: Int, imageHeight: Int) -> FaceLayout? {
        guard !landmarks.outerLips.isEmpty,
              let frame = FaceFrame(pupilA: landmarks.leftPupil, pupilB: landmarks.rightPupil, mouth: mean(landmarks.outerLips))
        else { return nil }
        let lm = viewerOrdered(landmarks, frame: frame)
        let face = { (points: [Point2]) in points.map(frame.toFace) }
        let bounds = Geometry.rectangle(width: imageWidth, height: imageHeight)
        func shape(_ kind: RegionKind, _ outline: [Point2], holes: [[Point2]] = []) -> RegionShape {
            RegionShape(
                kind: kind,
                outline: Geometry.clip(outline, toConvex: bounds),
                holes: holes.map { Geometry.clip($0, toConvex: bounds) }.filter { $0.count >= 3 }
            )
        }

        let eyes = face(lm.leftEye + lm.rightEye)
        let lips = face(lm.outerLips)
        let corners = lips.sorted { $0.x < $1.x }
        let eyeBottom = eyes.map(\.y).max() ?? 0.1
        let mouthLine = ((corners.first?.y ?? 1) + (corners.last?.y ?? 1)) / 2
        let eyeToMouth = max(mouthLine - eyeBottom, 0.3)
        let browTop = face(lm.leftBrow + lm.rightBrow).map(\.y).min() ?? -0.35
        let lipBottom = lips.map(\.y).max() ?? 1.3
        let jawBottom = max(face(lm.faceContour).map(\.y).max() ?? 1.8, lipBottom + 0.2)

        let cheekY = eyeBottom + cheekCenterFromEyeToMouth * eyeToMouth
        let cheekRadii = Point2(cheekRadiusX, cheekRadiusYFromEyeToMouth * eyeToMouth)
        let chinY = lipBottom + chinCenterFromLipToJaw * (jawBottom - lipBottom)
        let chinRadii = Point2(chinRadiusX, chinRadiusYFromLipToJaw * (jawBottom - lipBottom))
        let skin = [
            shape(.leftCheek, frame.ellipse(center: Point2(-cheekCenterX, cheekY), radii: cheekRadii)),
            shape(.rightCheek, frame.ellipse(center: Point2(cheekCenterX, cheekY), radii: cheekRadii)),
            shape(.forehead, frame.ellipse(center: Point2(0, browTop - foreheadGapAboveBrows - foreheadRadii.y), radii: foreheadRadii)),
            shape(.chin, frame.ellipse(center: Point2(0, chinY), radii: chinRadii)),
        ]

        let lipBands = lipShapes(outer: lips, inner: face(lm.innerLips))
        let upperLip = lipBands.map { shape(.upperLip, $0.upper.map(frame.toImage)) }
        let lowerLip = lipBands.map { shape(.lowerLip, $0.lower.map(frame.toImage)) }

        let eyeLayouts = [
            eyeLayout(pupil: lm.leftPupil, opening: lm.leftEye, frame: frame, iris: .leftIris, white: .leftEyeWhite, shape: shape),
            eyeLayout(pupil: lm.rightPupil, opening: lm.rightEye, frame: frame, iris: .rightIris, white: .rightEyeWhite, shape: shape),
        ]

        let hairOutline = hairArc(scale: hairBand.outer, browTop: browTop, reversed: false)
            + hairArc(scale: hairBand.inner, browTop: browTop, reversed: true)
        let hair = shape(.hair, hairOutline.map(frame.toImage))

        // Pigmentation sites, built in face units and drawn through `shape` so they are clipped too.
        func faceShape(_ kind: RegionKind, _ outline: [Point2], holes: [[Point2]] = []) -> RegionShape {
            shape(kind, outline.map(frame.toImage), holes: holes.map { $0.map(frame.toImage) })
        }
        let cheekTop = cheekY - cheekRadii.y
        var pigmentation = PigmentationLayout()
        pigmentation.leftUnderEye = underEye(face(lm.leftEye), kind: .leftUnderEye, cheekTop: cheekTop, shape: faceShape)
        pigmentation.rightUnderEye = underEye(face(lm.rightEye), kind: .rightUnderEye, cheekTop: cheekTop, shape: faceShape)
        pigmentation.cheekThirds = [-cheekCenterX, cheekCenterX].enumerated().map { i, x in
            let kind: RegionKind = i == 0 ? .leftCheek : .rightCheek
            let ellipse = faceEllipse(center: Point2(x, cheekY), radii: cheekRadii)
            let third = cheekRadii.y / 3
            func band(_ top: Double, _ bottom: Double) -> RegionShape {
                faceShape(kind, Geometry.clip(ellipse, toConvex: [Point2(x - 1, top), Point2(x + 1, top), Point2(x + 1, bottom), Point2(x - 1, bottom)]))
            }
            return CheekThirds(top: band(cheekY - 1, cheekY - third), bottom: band(cheekY + third, cheekY + 1))
        }
        if let border = lipBorders(outer: lips) {
            let width = border.right.x - border.left.x
            let xm = (border.left.x + border.right.x) / 2
            let inner = face(lm.innerLips).map(\.y)
            if let innerTop = inner.min(), let innerBottom = inner.max() {
                pigmentation.lipOpening = (innerBottom - innerTop) / width
                pigmentation.cornerLift = ((innerTop + innerBottom) / 2 - (border.left.y + border.right.y) / 2) / width
            }
            pigmentation.mouthWidth = width
            func top(_ x: Double) -> Double { Geometry.interpolateY(border.top, at: x) }
            func bottom(_ x: Double) -> Double { Geometry.interpolateY(border.bottom, at: x) }
            let noseBottom = face(lm.nose).map(\.y).max() ?? (top(xm) - 0.3)
            let chinTop = chinY - chinRadii.y
            let start = border.left.x + width * mouthBandCornerMargin
            let step = width * (1 - 2 * mouthBandCornerMargin) / Double(mouthBandSteps)
            let xs = (0...mouthBandSteps).map { start + step * Double($0) }

            func aboveLower(_ x: Double) -> Double { top(x) - lipClearance }
            func aboveUpper(_ x: Double) -> Double {
                min(max(top(x) - lipClearance - aboveLipHeight, noseBottom + noseClearance), aboveLower(x))
            }
            let philtrum = [xm - philtrumHalfWidth, xm, xm + philtrumHalfWidth]
            pigmentation.aboveLip = faceShape(
                .aboveLip,
                xs.map { Point2($0, aboveLower($0)) } + xs.reversed().map { Point2($0, aboveUpper($0)) },
                holes: [philtrum.map { Point2($0, aboveUpper($0)) } + philtrum.reversed().map { Point2($0, aboveLower($0)) }]
            )
            func belowUpper(_ x: Double) -> Double { bottom(x) + lipClearance }
            func belowLower(_ x: Double) -> Double {
                max(min(bottom(x) + lipClearance + belowLipHeight, chinTop - chinClearance), belowUpper(x))
            }
            pigmentation.belowLip = faceShape(
                .belowLip, xs.map { Point2($0, belowUpper($0)) } + xs.reversed().map { Point2($0, belowLower($0)) }
            )

            let contour = face(lm.faceContour)
            for (corner, side) in [(border.left, -1.0), (border.right, 1.0)] {
                let cornerShape = faceShape(
                    side < 0 ? .leftMouthCorner : .rightMouthCorner,
                    faceEllipse(center: corner + Point2(side * mouthCornerOffset.x, mouthCornerOffset.y), radii: mouthCornerRadii)
                )
                let lowerCenter = corner + Point2(side * lowerCheekOffset.x, lowerCheekOffset.y)
                var lowerCheek: RegionShape?
                if let jaw = jawX(contour, side: side, at: lowerCenter.y),
                   abs(lowerCenter.x) + lowerCheekRadii.x <= abs(jaw) - jawClearance {
                    lowerCheek = faceShape(
                        side < 0 ? .leftLowerCheek : .rightLowerCheek, faceEllipse(center: lowerCenter, radii: lowerCheekRadii)
                    )
                }
                if side < 0 {
                    pigmentation.leftMouthCorner = cornerShape
                    pigmentation.leftLowerCheek = lowerCheek
                } else {
                    pigmentation.rightMouthCorner = cornerShape
                    pigmentation.rightLowerCheek = lowerCheek
                }
            }
        }
        if let leftInner = innerCorner(face(lm.leftEye)), let rightInner = innerCorner(face(lm.rightEye)),
           rightInner.x - leftInner.x > 2 * bridgeInset {
            let y = (leftInner.y + rightInner.y) / 2
            let x0 = leftInner.x + bridgeInset, x1 = rightInner.x - bridgeInset
            pigmentation.noseBridge = faceShape(.forehead, [
                Point2(x0, y - bridgeHalfHeight), Point2(x1, y - bridgeHalfHeight),
                Point2(x1, y + bridgeHalfHeight), Point2(x0, y + bridgeHalfHeight),
            ])
        }

        return FaceLayout(
            frame: frame, skin: skin, upperLip: upperLip, lowerLip: lowerLip, eyes: eyeLayouts, hair: hair,
            pigmentation: pigmentation
        )
    }

    /// The band under one eye (points in the face frame), or `nil` when the eye outline is unusable or
    /// the band would be too thin. Eye points are never indexed: the outline is split at its extreme-x
    /// points and the lower chain is the lid.
    private static func underEye(
        _ eye: [Point2], kind: RegionKind, cheekTop: Double,
        shape: (RegionKind, [Point2], [[Point2]]) -> RegionShape
    ) -> UnderEyeLayout? {
        guard eye.count >= 4,
              let li = eye.indices.min(by: { eye[$0].x < eye[$1].x }),
              let ri = eye.indices.max(by: { eye[$0].x < eye[$1].x }),
              li != ri, eye[ri].x - eye[li].x > 0
        else { return nil }
        let lower = topFirst(splitCycle(eye, at: li, ri)).1
        let (inner, outer) = abs(eye[li].x) < abs(eye[ri].x) ? (eye[li], eye[ri]) : (eye[ri], eye[li])
        let xs = (0...underEyeSteps).map { i -> Double in
            let t = underEyeSpan.from + (underEyeSpan.to - underEyeSpan.from) * Double(i) / Double(underEyeSteps)
            return inner.x + (outer.x - inner.x) * t
        }
        let near = xs.map { Geometry.interpolateY(lower, at: $0) + underEyeBand.from }
        let far = xs.indices.map { i in
            max(min(Geometry.interpolateY(lower, at: xs[i]) + underEyeBand.to, cheekTop - underEyeGapAboveCheek), near[i])
        }
        guard far[underEyeSteps / 2] - near[underEyeSteps / 2] >= underEyeMinThickness else { return nil }
        // The strip between fractions `a` and `b` of the band's thickness.
        func strip(_ a: Double, _ b: Double) -> RegionShape {
            let edge = { (f: Double) in xs.indices.map { Point2(xs[$0], near[$0] + (far[$0] - near[$0]) * f) } }
            return shape(kind, edge(a) + edge(b).reversed(), [])
        }
        return UnderEyeLayout(
            band: strip(0, 1),
            farHalf: strip(0.5, 1),
            rows: (0..<underEyeRows).map { strip(Double($0) / Double(underEyeRows), Double($0 + 1) / Double(underEyeRows)) }
        )
    }

    /// Ellipse in face units (`FaceFrame.ellipse` returns image pixels).
    private static func faceEllipse(center: Point2, radii: Point2, segments: Int = 32) -> [Point2] {
        (0..<segments).map { i in
            let t = Double(i) / Double(segments) * 2 * .pi
            return center + Point2(radii.x * cos(t), radii.y * sin(t))
        }
    }

    /// The end of an eye outline nearer the middle of the face.
    private static func innerCorner(_ eye: [Point2]) -> Point2? {
        guard let left = eye.min(by: { $0.x < $1.x }), let right = eye.max(by: { $0.x < $1.x }) else { return nil }
        return abs(left.x) < abs(right.x) ? left : right
    }

    /// x of the jaw line on one side (`side` −1 or 1) at height `y`, or `nil` when the face contour
    /// doesn't reach that height there.
    private static func jawX(_ contour: [Point2], side: Double, at y: Double) -> Double? {
        let points = contour.filter { $0.x * side > 0 }.sorted { $0.y < $1.y }
        guard let first = points.first, let last = points.last, first.y <= y, y <= last.y else { return nil }
        return Geometry.interpolateY(points.map { Point2($0.y, $0.x) }, at: y)
    }

    /// The outer lip contour's corners (its extreme points along the pupil line) and the two chains
    /// between them, each sorted by x.
    static func lipBorders(outer: [Point2]) -> (left: Point2, right: Point2, top: [Point2], bottom: [Point2])? {
        guard outer.count >= 4,
              let li = outer.indices.min(by: { outer[$0].x < outer[$1].x }),
              let ri = outer.indices.max(by: { outer[$0].x < outer[$1].x }),
              li != ri
        else { return nil }
        let (top, bottom) = topFirst(splitCycle(outer, at: li, ri))
        return (outer[li], outer[ri], top, bottom)
    }

    /// Splits the lips into upper and lower bands in the face frame. The outer contour is cut at the
    /// mouth corners (its extreme points along the pupil line), and the inner contour is cut where it
    /// passes those corners, so the split follows the line between the lips at any head tilt.
    static func lipShapes(outer: [Point2], inner: [Point2]) -> (upper: [Point2], lower: [Point2])? {
        guard inner.count >= 3, let (left, right, outerTop, outerBottom) = lipBorders(outer: outer) else { return nil }
        // Put the corners into the inner cycle on the edges facing them, then split it there too.
        guard let innerWithCorners = insertCorners(into: inner, left: left, right: right) else { return nil }
        let innerChains = splitCycle(innerWithCorners.points, at: innerWithCorners.left, innerWithCorners.right)
        let (innerTop, innerBottom) = topFirst(innerChains)

        let width = right.x - left.x
        guard width > 0 else { return nil }
        let start = left.x + width * lipCornerMargin
        let step = width * (1 - 2 * lipCornerMargin) / Double(lipSteps)
        let xs: [Double] = (0...lipSteps).map { start + step * Double($0) }
        func band(_ outerChain: [Point2], _ innerChain: [Point2]) -> [Point2] {
            let near = xs.map { x -> Point2 in
                let o = Geometry.interpolateY(outerChain, at: x), n = Geometry.interpolateY(innerChain, at: x)
                return Point2(x, o + (n - o) * lipBand.from)
            }
            let far = xs.map { x -> Point2 in
                let o = Geometry.interpolateY(outerChain, at: x), n = Geometry.interpolateY(innerChain, at: x)
                return Point2(x, o + (n - o) * lipBand.to)
            }
            return near + far.reversed()
        }
        return (band(outerTop, innerTop), band(outerBottom, innerBottom))
    }

    /// The two paths between indices `a` and `b` of a closed polygon, each sorted by x.
    private static func splitCycle(_ points: [Point2], at a: Int, _ b: Int) -> ([Point2], [Point2]) {
        func walk(from start: Int, to end: Int) -> [Point2] {
            var path = [points[start]]
            var i = start
            while i != end {
                i = (i + 1) % points.count
                path.append(points[i])
            }
            return path.sorted { $0.x < $1.x }
        }
        return (walk(from: a, to: b), walk(from: b, to: a))
    }

    private static func topFirst(_ chains: ([Point2], [Point2])) -> ([Point2], [Point2]) {
        mean(chains.0).y <= mean(chains.1).y ? chains : (chains.1, chains.0)
    }

    private static func insertCorners(into inner: [Point2], left: Point2, right: Point2) -> (points: [Point2], left: Int, right: Int)? {
        let n = inner.count
        let midX = (0..<n).map { (inner[$0].x + inner[($0 + 1) % n].x) / 2 }
        guard let leftEdge = midX.indices.min(by: { midX[$0] < midX[$1] }),
              let rightEdge = midX.indices.max(by: { midX[$0] < midX[$1] }),
              leftEdge != rightEdge
        else { return nil }
        var points: [Point2] = []
        var leftIndex = 0, rightIndex = 0
        for i in 0..<n {
            points.append(inner[i])
            if i == leftEdge { leftIndex = points.count; points.append(left) }
            if i == rightEdge { rightIndex = points.count; points.append(right) }
        }
        return (points, leftIndex, rightIndex)
    }

    private static func eyeLayout(
        pupil: Point2, opening: [Point2], frame: FaceFrame, iris: RegionKind, white: RegionKind,
        shape: (RegionKind, [Point2], [[Point2]]) -> RegionShape
    ) -> EyeLayout {
        let local = opening.map(frame.toFace)
        let xs = local.map(\.x), ys = local.map(\.y)
        let width = (xs.max() ?? 0) - (xs.min() ?? 0)
        let height = (ys.max() ?? 0) - (ys.min() ?? 0)
        let radius = irisRadius * frame.unit
        let ring = Geometry.clip(opening, toConvex: circlePolygon(center: pupil, radius: radius * irisRing.outer))
        let pupilHole = Geometry.clip(opening, toConvex: circlePolygon(center: pupil, radius: radius * irisRing.inner))
        let irisDisc = Geometry.clip(opening, toConvex: circlePolygon(center: pupil, radius: radius * eyeWhiteExclusion))
        return EyeLayout(
            pupil: pupil,
            opening: opening,
            openness: width > 0 ? height / width : 0,
            iris: shape(iris, ring, pupilHole.count >= 3 ? [pupilHole] : []),
            white: shape(white, opening, irisDisc.count >= 3 ? [irisDisc] : [])
        )
    }

    private static func hairArc(scale: Double, browTop: Double, reversed: Bool) -> [Point2] {
        let steps = 24
        let arc = (0...steps).map { i -> Point2 in
            let degrees = hairArcDegrees.from + (hairArcDegrees.to - hairArcDegrees.from) * Double(i) / Double(steps)
            let t = degrees * .pi / 180
            return Point2(scale * skullRadii.x * cos(t), browTop - scale * skullRadii.y * sin(t))
        }
        return reversed ? arc.reversed() : arc
    }

    /// Re-labels eyes, pupils and brows so "left" is the viewer's left in the face frame.
    private static func viewerOrdered(_ lm: FaceLandmarks, frame: FaceFrame) -> FaceLandmarks {
        guard frame.toFace(lm.leftPupil).x > frame.toFace(lm.rightPupil).x else { return lm }
        var swapped = lm
        swap(&swapped.leftPupil, &swapped.rightPupil)
        swap(&swapped.leftEye, &swapped.rightEye)
        swap(&swapped.leftBrow, &swapped.rightBrow)
        return swapped
    }
}

func mean(_ points: [Point2]) -> Point2 {
    guard !points.isEmpty else { return .zero }
    return points.reduce(.zero, +) / Double(points.count)
}
