import CoreGraphics
import Foundation

/// A point in upright image pixels (top-left origin, y down) unless stated otherwise.
typealias Point2 = SIMD2<Double>

extension Point2 {
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    func dot(_ other: Point2) -> Double { x * other.x + y * other.y }
    var length: Double { (x * x + y * y).squareRoot() }
}

/// A sampled area: inside `outline` and outside every hole.
struct RegionShape: Sendable, Equatable {
    var kind: RegionKind
    var outline: [Point2]
    var holes: [[Point2]] = []

    func contains(_ p: Point2) -> Bool {
        Geometry.contains(outline, p) && !holes.contains { Geometry.contains($0, p) }
    }

    /// Integer pixel bounds (inclusive) clamped to the image.
    func pixelBounds(width: Int, height: Int) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        guard let first = outline.first else { return nil }
        var lo = first, hi = first
        for p in outline {
            lo = Point2(min(lo.x, p.x), min(lo.y, p.y))
            hi = Point2(max(hi.x, p.x), max(hi.y, p.y))
        }
        let minX = max(0, Int(lo.x.rounded(.down))), minY = max(0, Int(lo.y.rounded(.down)))
        let maxX = min(width - 1, Int(hi.x.rounded(.up))), maxY = min(height - 1, Int(hi.y.rounded(.up)))
        guard minX <= maxX, minY <= maxY else { return nil }
        return (minX, minY, maxX, maxY)
    }

    var area: Double {
        abs(Geometry.signedArea(outline)) - holes.reduce(0) { $0 + abs(Geometry.signedArea($1)) }
    }

    var isEmpty: Bool { outline.count < 3 || area <= 0 }
}

enum Geometry {
    /// Even-odd point-in-polygon test.
    static func contains(_ polygon: [Point2], _ p: Point2) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y) {
                let xCross = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
                if p.x < xCross { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    static func signedArea(_ polygon: [Point2]) -> Double {
        guard polygon.count >= 3 else { return 0 }
        var sum = 0.0
        for i in polygon.indices {
            let a = polygon[i], b = polygon[(i + 1) % polygon.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }

    /// Sutherland–Hodgman: clips any simple polygon against a convex one.
    static func clip(_ subject: [Point2], toConvex clipPolygon: [Point2]) -> [Point2] {
        guard subject.count >= 3, clipPolygon.count >= 3 else { return [] }
        let orientation: Double = signedArea(clipPolygon) >= 0 ? 1 : -1
        var output = subject
        for i in clipPolygon.indices {
            let a = clipPolygon[i], b = clipPolygon[(i + 1) % clipPolygon.count]
            let edge = b - a
            func side(_ p: Point2) -> Double { orientation * (edge.x * (p.y - a.y) - edge.y * (p.x - a.x)) }
            let input = output
            output = []
            guard let last = input.last else { break }
            var previous = last
            for current in input {
                let sc = side(current), sp = side(previous)
                if sc >= 0 {
                    if sp < 0 { output.append(intersection(previous, current, sp, sc)) }
                    output.append(current)
                } else if sp >= 0 {
                    output.append(intersection(previous, current, sp, sc))
                }
                previous = current
            }
        }
        return output.count >= 3 ? output : []
    }

    private static func intersection(_ p: Point2, _ q: Point2, _ sp: Double, _ sq: Double) -> Point2 {
        let t = sp / (sp - sq)
        return p + (q - p) * t
    }

    static func rectangle(width: Int, height: Int) -> [Point2] {
        [Point2(0, 0), Point2(Double(width), 0), Point2(Double(width), Double(height)), Point2(0, Double(height))]
    }

    /// Linear interpolation of y at `x` along a polyline whose points are sorted by x.
    static func interpolateY(_ chain: [Point2], at x: Double) -> Double {
        guard let first = chain.first, let last = chain.last else { return 0 }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for i in 1..<chain.count where chain[i].x >= x {
            let a = chain[i - 1], b = chain[i]
            let t = b.x == a.x ? 0 : (x - a.x) / (b.x - a.x)
            return a.y + (b.y - a.y) * t
        }
        return last.y
    }
}

/// A face-aligned frame: origin midway between the pupils, x towards the viewer's right along the
/// pupil line, y perpendicular to it towards the mouth, unit = inter-pupil distance. Region shapes are
/// laid out here so head tilt and mirrored photos need no special cases.
struct FaceFrame: Sendable, Equatable {
    let origin: Point2
    let xAxis: Point2
    let yAxis: Point2
    let unit: Double

    /// `mouth` decides which perpendicular is "down"; `x` then follows so the frame is never mirrored.
    init?(pupilA: Point2, pupilB: Point2, mouth: Point2) {
        let eyeLine = pupilB - pupilA
        let distance = eyeLine.length
        guard distance > 0 else { return nil }
        var down = Point2(-eyeLine.y, eyeLine.x) / distance
        let mid = (pupilA + pupilB) / 2
        if down.dot(mouth - mid) < 0 { down = -down }
        origin = mid
        yAxis = down
        xAxis = Point2(down.y, -down.x)
        unit = distance
    }

    func toImage(_ x: Double, _ y: Double) -> Point2 {
        origin + (xAxis * x + yAxis * y) * unit
    }

    func toImage(_ p: Point2) -> Point2 { toImage(p.x, p.y) }

    func toFace(_ p: Point2) -> Point2 {
        let d = p - origin
        return Point2(d.dot(xAxis), d.dot(yAxis)) / unit
    }

    /// Ellipse in face units, returned in image pixels.
    func ellipse(center: Point2, radii: Point2, segments: Int = 32) -> [Point2] {
        (0..<segments).map { i in
            let t = Double(i) / Double(segments) * 2 * .pi
            return toImage(center.x + radii.x * cos(t), center.y + radii.y * sin(t))
        }
    }
}

/// Circle directly in image pixels.
func circlePolygon(center: Point2, radius: Double, segments: Int = 32) -> [Point2] {
    (0..<segments).map { i in
        let t = Double(i) / Double(segments) * 2 * .pi
        return center + Point2(cos(t), sin(t)) * radius
    }
}
