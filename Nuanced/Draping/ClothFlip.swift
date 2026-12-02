import SwiftUI

/// The top drape being lifted by a corner: which corner, and how far it has been pulled from where
/// it lay, in view points. A trailing pull only ever moves the corner towards the leading side.
nonisolated struct ClothPull: Equatable, Sendable {
    var side: ClothSide
    var offset: CGVector

    /// Keeps the corner moving across the drape (never out past its own edge, which would fold the
    /// whole drape the wrong way) and only a little upwards, so the turned-over part stays below the face.
    func clamped(unit: CGFloat) -> ClothPull {
        let dx = side == .trailing ? min(offset.dx, 0) : max(offset.dx, 0)
        return ClothPull(side: side, offset: CGVector(dx: dx, dy: max(offset.dy, -0.3 * unit)))
    }

    /// How far across the view the corner has travelled, 0 at rest.
    func progress(viewWidth: CGFloat) -> CGFloat {
        abs(offset.dx) / max(viewWidth, 1)
    }
}

/// The fold for a pull. A lifted corner creases the drape along the line halfway between where the
/// corner lay and where it is now; the part past the crease turns over and lies on top, its back
/// showing, like a cloth lifted at one corner and drawn away.
nonisolated struct ClothFold: Equatable, Sendable {
    /// A point on the crease.
    let mid: CGPoint
    /// Unit vector from the corner's resting point towards where it is now.
    let normal: CGVector
    /// Foreshortening of the turned-over part, 1 when flat: it lifts off the drape mid-flip.
    let lift: CGFloat

    /// `nil` when the corner has barely moved and the drape lies flat.
    init?(corner: CGPoint, pull: CGVector, viewWidth: CGFloat) {
        let length = (pull.dx * pull.dx + pull.dy * pull.dy).squareRoot()
        guard length >= 0.5 else { return nil }
        normal = CGVector(dx: pull.dx / length, dy: pull.dy / length)
        mid = CGPoint(x: corner.x + pull.dx / 2, y: corner.y + pull.dy / 2)
        let progress = min(length / max(2 * viewWidth, 1), 1)
        lift = 1 - 0.2 * sin(.pi * progress)
    }

    /// Positive on the side the corner moved to (where the flat part and the flap lie), negative on
    /// the side it lifted from (where the drape underneath shows).
    func side(of point: CGPoint) -> CGFloat {
        (point.x - mid.x) * normal.dx + (point.y - mid.y) * normal.dy
    }

    /// Maps the drape onto its turned-over flap: a reflection across the crease, foreshortened by `lift`.
    var flapTransform: CGAffineTransform {
        let k = 1 + lift
        let nx = normal.dx, ny = normal.dy
        let along = mid.x * nx + mid.y * ny
        return CGAffineTransform(
            a: 1 - k * nx * nx, b: -k * nx * ny, c: -k * nx * ny, d: 1 - k * ny * ny,
            tx: k * along * nx, ty: k * along * ny
        )
    }

    /// The half of the plane on one side of the crease, as a large polygon for clipping.
    func halfPlane(kept: Bool, extent: CGFloat = 10_000) -> Path {
        let tangent = CGVector(dx: -normal.dy, dy: normal.dx)
        let sign: CGFloat = kept ? 1 : -1
        let a = CGPoint(x: mid.x - tangent.dx * extent, y: mid.y - tangent.dy * extent)
        let b = CGPoint(x: mid.x + tangent.dx * extent, y: mid.y + tangent.dy * extent)
        let push = CGVector(dx: normal.dx * extent * sign, dy: normal.dy * extent * sign)
        var path = Path()
        path.addLines([a, b, CGPoint(x: b.x + push.dx, y: b.y + push.dy), CGPoint(x: a.x + push.dx, y: a.y + push.dy)])
        path.closeSubpath()
        return path
    }

    /// A point `distance` from the crease on the kept (positive) or lifted (negative) side.
    func point(along distance: CGFloat) -> CGPoint {
        CGPoint(x: mid.x + normal.dx * distance, y: mid.y + normal.dy * distance)
    }
}

/// The drapes underneath moving up a place (one was lifted off) or down a place (one was put back),
/// with a soft spring as they settle.
nonisolated struct StackSettle: Equatable, Sendable {
    static let duration: TimeInterval = 0.7

    let start: Date
    /// +1 when every drape moved up a place, −1 when they moved down.
    let shift: CGFloat

    /// How far each drape still is from its new place, in places: `shift` at the start, then a damped
    /// spring that swings just past 0 and settles.
    func remaining(at date: Date) -> CGFloat {
        let t = max(date.timeIntervalSince(start), 0)
        guard t < Self.duration else { return 0 }
        let tau = 0.11, omega = 13.0
        return shift * CGFloat(exp(-t / tau) * (cos(omega * t) + sin(omega * t) / (omega * tau)))
    }
}

/// One movement of the top drape over time: lifted away, laid back down, or (with Reduce Motion) a
/// short slide and fade.
nonisolated struct ClothMotion: Equatable, Sendable {
    enum Path: Equatable, Sendable {
        /// The corner travels along a quadratic curve through `via`.
        case peel(from: CGVector, via: CGVector, to: CGVector)
        /// How far the drape has slid and faded away, 0 (resting) to 1 (gone).
        case fade(from: CGFloat, to: CGFloat)
    }

    enum Timing: Equatable, Sendable {
        /// A hand's pace: slow to lift, then a smooth sweep.
        case easeInOut
        /// Carries on from a flick: starts at `slope` (distance fractions per duration) and slows to a stop.
        case momentum(slope: CGFloat)
        /// Lies down softly.
        case easeOut
    }

    let side: ClothSide
    let path: Path
    let timing: Timing
    let start: Date
    let duration: TimeInterval
    /// `true` when the drape leaves the stack at the end; `false` when it lies back down on top.
    let endsLifted: Bool

    var end: Date { start.addingTimeInterval(duration) }

    /// Eased progress, 0 at `start` to 1 at `end`.
    func progress(at date: Date) -> CGFloat {
        let t = duration > 0 ? min(max(date.timeIntervalSince(start) / duration, 0), 1) : 1
        return Self.ease(CGFloat(t), timing)
    }

    static func ease(_ t: CGFloat, _ timing: Timing) -> CGFloat {
        switch timing {
        case .easeInOut:
            return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .momentum(let slope):
            // Cubic Hermite from (0, slope) to (1, 0): monotonic for slopes up to 3.
            let s = min(max(slope, 0), 3)
            return s * (t - 2 * t * t + t * t * t) + 3 * t * t - 2 * t * t * t
        case .easeOut:
            return 1 - pow(1 - t, 3)
        }
    }

    /// The corner's offset at `date`, for a peel.
    func offset(at date: Date) -> CGVector? {
        guard case .peel(let from, let via, let to) = path else { return nil }
        let e = progress(at: date), u = 1 - e
        return CGVector(
            dx: u * u * from.dx + 2 * u * e * via.dx + e * e * to.dx,
            dy: u * u * from.dy + 2 * u * e * via.dy + e * e * to.dy
        )
    }

    /// How far the drape has faded away at `date`, for a fade.
    func fade(at date: Date) -> CGFloat? {
        guard case .fade(let from, let to) = path else { return nil }
        return from + (to - from) * progress(at: date)
    }

    // MARK: - Building motions

    /// Where the corner must reach for the whole drape, flap and shadow, to be out of view: the
    /// crease well past the far side.
    static func awayOffset(_ side: ClothSide, layout: DrapeLayout, drop: CGFloat? = nil) -> CGVector {
        let corner = layout.corner(side)
        let creaseX: CGFloat = side == .trailing ? -100 : layout.viewSize.width + 100
        return CGVector(dx: 2 * (creaseX - corner.x), dy: drop ?? 0.6 * layout.unit)
    }

    /// The analyst's hand: lifts the corner a touch, then sweeps the drape away to the other side.
    static func handLift(_ side: ClothSide, layout: DrapeLayout, start: Date, duration: TimeInterval = 0.85) -> ClothMotion {
        let to = awayOffset(side, layout: layout)
        let via = CGVector(dx: to.dx * 0.3, dy: -0.3 * layout.unit)
        return ClothMotion(side: side, path: .peel(from: .zero, via: via, to: to), timing: .easeInOut, start: start, duration: duration, endsLifted: true)
    }

    /// Lays a lifted drape back on, coming in from the side it left by.
    static func layBack(_ side: ClothSide, layout: DrapeLayout, start: Date, duration: TimeInterval = 0.7) -> ClothMotion {
        let from = awayOffset(side, layout: layout)
        let via = CGVector(dx: from.dx * 0.3, dy: -0.25 * layout.unit)
        return ClothMotion(side: side, path: .peel(from: from, via: via, to: .zero), timing: .easeOut, start: start, duration: duration, endsLifted: false)
    }

    /// After a drag: carries on with the flick's momentum, either away or back down onto the stack.
    /// - Parameter velocity: The finger's velocity in points per second.
    static func release(
        _ pull: ClothPull, velocity: CGVector, lifts: Bool, layout: DrapeLayout, start: Date
    ) -> ClothMotion {
        let to = lifts
            ? awayOffset(pull.side, layout: layout, drop: min(max(pull.offset.dy + velocity.dy * 0.12, -0.3 * layout.unit), 0.9 * layout.unit))
            : .zero
        let distance = hypot(to.dx - pull.offset.dx, to.dy - pull.offset.dy)
        let direction = distance > 0 ? CGVector(dx: (to.dx - pull.offset.dx) / distance, dy: (to.dy - pull.offset.dy) / distance) : .zero
        let speed = max(velocity.dx * direction.dx + velocity.dy * direction.dy, 0)
        let duration = lifts
            ? min(max(Double(distance / max(speed, 1500)) * 1.3, 0.3), 0.65)
            : 0.4
        let slope = distance > 0 ? speed * CGFloat(duration) / distance : 0
        let via = CGVector(dx: (pull.offset.dx + to.dx) / 2, dy: (pull.offset.dy + to.dy) / 2)
        return ClothMotion(
            side: pull.side, path: .peel(from: pull.offset, via: via, to: to), timing: .momentum(slope: slope),
            start: start, duration: duration, endsLifted: lifts
        )
    }

    /// Reduce Motion: a short slide-and-fade away, or back.
    static func fade(_ side: ClothSide, away: Bool, start: Date) -> ClothMotion {
        ClothMotion(side: side, path: .fade(from: away ? 0 : 1, to: away ? 1 : 0), timing: .easeOut, start: start, duration: 0.3, endsLifted: away)
    }

    /// Whether a drag let go here should carry the drape away rather than lay it back: a flick that
    /// would carry it well across, or a pull past a third that isn't being flicked back.
    static func shouldLift(_ pull: ClothPull, predictedEnd: CGVector, viewWidth: CGFloat) -> Bool {
        let now = pull.progress(viewWidth: viewWidth)
        let then = ClothPull(side: pull.side, offset: predictedEnd).clamped(unit: .greatestFiniteMagnitude).progress(viewWidth: viewWidth)
        return then > 0.6 || (now > 0.3 && then >= now * 0.8)
    }
}
