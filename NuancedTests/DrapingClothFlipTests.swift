import Foundation
import SwiftUI
import Testing
@testable import Nuanced

struct DrapingClothFlipTests {
    private func close(_ a: CGPoint, _ b: CGPoint, within tolerance: CGFloat = 0.01) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
    }

    @Test func aBarelyMovedCornerLiesFlat() {
        #expect(ClothFold(corner: CGPoint(x: 400, y: 600), pull: CGVector(dx: -0.2, dy: 0.1), viewWidth: 400) == nil)
    }

    /// The crease is the perpendicular bisector: the lifted corner lands under the finger.
    @Test func theCornerLandsWhereItWasPulled() throws {
        let corner = CGPoint(x: 393, y: 620)
        for pull in [CGVector(dx: -120, dy: 0), CGVector(dx: -300, dy: 40), CGVector(dx: -60, dy: -25)] {
            let fold = try #require(ClothFold(corner: corner, pull: pull, viewWidth: 393))
            let target = CGPoint(x: corner.x + pull.dx, y: corner.y + pull.dy)
            #expect(fold.side(of: corner) < 0, "the corner starts on the lifted side")
            #expect(fold.side(of: target) > 0)
            // Turned over onto the far side, foreshortened by `lift` while it's lifted.
            let mapped = corner.applying(fold.flapTransform)
            #expect(abs(fold.side(of: mapped) - fold.lift * abs(fold.side(of: corner))) < 0.01)
            // Points on the crease don't move.
            #expect(close(fold.mid.applying(fold.flapTransform), fold.mid))
        }
        // Pulled all the way across it lies flat again (no foreshortening): the corner is exactly
        // where it was pulled to.
        let across = CGVector(dx: -2 * 393, dy: 30)
        let fold = try #require(ClothFold(corner: corner, pull: across, viewWidth: 393))
        #expect(abs(fold.lift - 1) < 0.001)
        #expect(close(corner.applying(fold.flapTransform), CGPoint(x: corner.x + across.dx, y: corner.y + across.dy), within: 0.5))
    }

    @Test func halfPlanesSplitAtTheCrease() throws {
        let fold = try #require(ClothFold(corner: CGPoint(x: 393, y: 620), pull: CGVector(dx: -200, dy: 0), viewWidth: 393))
        #expect(fold.halfPlane(kept: true).contains(CGPoint(x: 100, y: 700)))
        #expect(!fold.halfPlane(kept: true).contains(CGPoint(x: 350, y: 700)))
        #expect(fold.halfPlane(kept: false).contains(CGPoint(x: 350, y: 700)))
        #expect(fold.lift < 1 && fold.lift >= 0.8)
    }

    @Test func pullsOnlyMoveAcrossTheDrape() {
        let pushedOut = ClothPull(side: .trailing, offset: CGVector(dx: 50, dy: -200)).clamped(unit: 100)
        #expect(pushedOut.offset.dx == 0)
        #expect(pushedOut.offset.dy == -30, "only a little upwards, to stay below the face")
        let leading = ClothPull(side: .leading, offset: CGVector(dx: -40, dy: 10)).clamped(unit: 100)
        #expect(leading.offset.dx == 0)
        #expect(leading.offset.dy == 10)
    }

    @Test(arguments: [ClothMotion.Timing.easeInOut, .easeOut, .momentum(slope: 0), .momentum(slope: 2.5), .momentum(slope: 9)])
    func easingRunsFromZeroToOneWithoutGoingBack(timing: ClothMotion.Timing) {
        #expect(abs(ClothMotion.ease(0, timing)) < 1e-9)
        #expect(abs(ClothMotion.ease(1, timing) - 1) < 1e-9)
        var previous: CGFloat = 0
        for step in 1...100 {
            let value = ClothMotion.ease(CGFloat(step) / 100, timing)
            #expect(value >= previous - 1e-9)
            #expect(value <= 1 + 1e-9, "no overshoot, which would fold the drape the wrong way")
            previous = value
        }
    }

    private var layout: DrapeLayout {
        get throws {
            let anchors = DrapeAnchors(result: try Samples.result("portrait-1"))
            return DrapeLayout(anchors: anchors, viewSize: CGSize(width: 393, height: 852), insets: EdgeInsets(top: 120, leading: 12, bottom: 340, trailing: 12))
        }
    }

    @Test func aHandLiftCarriesTheWholeDrapeOutOfView() throws {
        let layout = try layout
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let motion = ClothMotion.handLift(.trailing, layout: layout, start: start)
        #expect(motion.endsLifted)
        #expect(motion.offset(at: start) == .zero)
        let end = try #require(motion.offset(at: motion.end))
        #expect(end == ClothMotion.awayOffset(.trailing, layout: layout))
        let fold = try #require(ClothFold(corner: layout.corner(.trailing), pull: end, viewWidth: layout.viewSize.width))
        // Every corner of the view is on the lifted side, and the flap is past the far edge.
        for point in [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 852), CGPoint(x: 393, y: 0), CGPoint(x: 393, y: 852)] {
            #expect(fold.side(of: point) < 0)
        }
        #expect(layout.outline.applying(fold.flapTransform).boundingRect.maxX < 0)
        // It starts slowly, like a hand lifting.
        let early = try #require(motion.offset(at: start.addingTimeInterval(motion.duration * 0.1)))
        #expect(abs(early.dx) < abs(end.dx) * 0.05)
    }

    @Test func layingBackEndsFlat() throws {
        let layout = try layout
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let motion = ClothMotion.layBack(.leading, layout: layout, start: start)
        #expect(!motion.endsLifted)
        #expect(motion.offset(at: start) == ClothMotion.awayOffset(.leading, layout: layout))
        #expect(motion.offset(at: motion.end) == .zero)
        #expect(motion.offset(at: motion.end.addingTimeInterval(5)) == .zero)
    }

    @Test func releasingDecidesFromDistanceAndFlick() throws {
        let layout = try layout
        let width = layout.viewSize.width
        let small = ClothPull(side: .trailing, offset: CGVector(dx: -40, dy: 0))
        #expect(!ClothMotion.shouldLift(small, predictedEnd: CGVector(dx: -60, dy: 0), viewWidth: width))
        #expect(ClothMotion.shouldLift(small, predictedEnd: CGVector(dx: -300, dy: 0), viewWidth: width), "a quick flick")
        let far = ClothPull(side: .trailing, offset: CGVector(dx: -150, dy: 0))
        #expect(ClothMotion.shouldLift(far, predictedEnd: CGVector(dx: -150, dy: 0), viewWidth: width), "let go past a third")
        #expect(!ClothMotion.shouldLift(far, predictedEnd: CGVector(dx: -40, dy: 0), viewWidth: width), "flicked back towards its corner")

        let start = Date(timeIntervalSinceReferenceDate: 0)
        let away = ClothMotion.release(far, velocity: CGVector(dx: -1800, dy: 0), lifts: true, layout: layout, start: start)
        #expect(away.endsLifted)
        #expect(away.offset(at: start) == far.offset, "carries on from where the finger let go")
        #expect(abs((try #require(away.offset(at: away.end))).dx - ClothMotion.awayOffset(.trailing, layout: layout).dx) < 0.001)
        let back = ClothMotion.release(far, velocity: .zero, lifts: false, layout: layout, start: start)
        #expect(back.offset(at: back.end) == .zero)
    }

    @Test func reduceMotionFades() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let away = ClothMotion.fade(.trailing, away: true, start: start)
        #expect(away.fade(at: start) == 0)
        #expect(away.fade(at: away.end) == 1)
        #expect(away.offset(at: start) == nil)
        let back = ClothMotion.fade(.trailing, away: false, start: start)
        #expect(back.fade(at: back.end) == 0)
    }

    @Test func theStackSettlesWithASoftSpring() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let settle = StackSettle(start: start, shift: 1)
        #expect(abs(settle.remaining(at: start) - 1) < 1e-9)
        #expect(settle.remaining(at: start.addingTimeInterval(StackSettle.duration)) == 0)
        let samples = stride(from: 0.0, to: StackSettle.duration, by: 0.01).map { settle.remaining(at: start.addingTimeInterval($0)) }
        #expect(samples.contains { $0 < 0 }, "swings just past its place")
        #expect(samples.allSatisfy { $0 > -0.2 }, "but only just")
        #expect(abs(samples.last ?? 1) < 0.01)
    }
}
