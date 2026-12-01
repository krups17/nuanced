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

    var allShapes: [RegionShape] {
        skin + [upperLip, lowerLip].compactMap { $0 } + eyes.flatMap { [$0.iris, $0.white] } + [hair]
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

        return FaceLayout(frame: frame, skin: skin, upperLip: upperLip, lowerLip: lowerLip, eyes: eyeLayouts, hair: hair)
    }

    /// Splits the lips into upper and lower bands in the face frame. The outer contour is cut at the
    /// mouth corners (its extreme points along the pupil line), and the inner contour is cut where it
    /// passes those corners, so the split follows the line between the lips at any head tilt.
    static func lipShapes(outer: [Point2], inner: [Point2]) -> (upper: [Point2], lower: [Point2])? {
        guard outer.count >= 4, inner.count >= 3,
              let li = outer.indices.min(by: { outer[$0].x < outer[$1].x }),
              let ri = outer.indices.max(by: { outer[$0].x < outer[$1].x }),
              li != ri
        else { return nil }
        let left = outer[li], right = outer[ri]
        let outerChains = splitCycle(outer, at: li, ri)
        // Put the corners into the inner cycle on the edges facing them, then split it there too.
        guard let innerWithCorners = insertCorners(into: inner, left: left, right: right) else { return nil }
        let innerChains = splitCycle(innerWithCorners.points, at: innerWithCorners.left, innerWithCorners.right)
        let (outerTop, outerBottom) = topFirst(outerChains)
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
