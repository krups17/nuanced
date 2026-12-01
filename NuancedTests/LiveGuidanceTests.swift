import CoreGraphics
import FaceScan
import Testing
@testable import Nuanced

struct LiveGuidanceTests {
    private let guide = CGRect(x: 100, y: 100, width: 400, height: 528)
    /// 70% of the guide's width, centred in it.
    private let goodFace = CGRect(x: 160, y: 264, width: 280, height: 200)

    private func evaluate(_ face: CGRect, issues: [QualityIssue] = [], previous: CGRect? = nil) throws -> LiveGuidance {
        try LiveGuidance.evaluate(Samples.face(in: face, issues: issues), guide: guide, previousFace: previous).0
    }

    @Test func noFace() {
        let (guidance, face) = LiveGuidance.evaluate(nil, guide: guide, previousFace: nil)
        #expect(guidance == .findFace)
        #expect(face == nil)
    }

    @Test func readyWhenFramedStillAndWellLit() throws {
        #expect(try evaluate(goodFace) == .ready)
        #expect(try evaluate(goodFace, previous: goodFace.offsetBy(dx: 8, dy: -5)) == .ready)
    }

    @Test func reportsTheFaceBox() throws {
        let (_, face) = try LiveGuidance.evaluate(Samples.face(in: goodFace), guide: guide, previousFace: nil)
        #expect(face == goodFace)
    }

    @Test func framing() throws {
        #expect(try evaluate(CGRect(x: 225, y: 300, width: 150, height: 110)) == .moveCloser)
        #expect(try evaluate(CGRect(x: 100, y: 200, width: 400, height: 300)) == .moveBack)
        #expect(try evaluate(goodFace.offsetBy(dx: -150, dy: 0)) == .centre)
        #expect(try evaluate(goodFace.offsetBy(dx: 0, dy: 200)) == .centre)
    }

    @Test func oneFaceComesFirst() throws {
        #expect(try evaluate(CGRect(x: 225, y: 300, width: 150, height: 110), issues: [.multipleFaces]) == .oneFace)
    }

    @Test func turnedHead() throws {
        #expect(try evaluate(goodFace, issues: [.headTurned, .underexposed]) == .faceCamera)
    }

    @Test func movingFace() throws {
        #expect(try evaluate(goodFace, previous: goodFace.offsetBy(dx: 40, dy: 0)) == .holdStill)
    }

    @Test func lightingComesFromTheEngineInPriorityOrder() throws {
        #expect(try evaluate(goodFace, issues: [.colorCast, .underexposed]) == .light(.underexposed))
        #expect(try evaluate(goodFace, issues: [.clippedHighlights]) == .light(.clippedHighlights))
        #expect(try evaluate(goodFace, issues: [.colorCast]) == .light(.colorCast))
    }

    /// These depend on the preview frame's low resolution, not on the photo that will be taken.
    @Test func ignoresResolutionDependentIssues() throws {
        #expect(try evaluate(goodFace, issues: [.faceTooSmall, .eyesNotMeasurable, .lipsNotMeasurable]) == .ready)
    }

    @Test func faceBoxSpansCheeksToChin() throws {
        let result = try Samples.result()
        let box = try #require(LiveGuidance.faceBox(result))
        let skinAndLips = result.regions.filter {
            [.leftCheek, .rightCheek, .forehead, .chin, .upperLip, .lowerLip].contains($0.kind)
        }
        for point in skinAndLips.flatMap(\.outline) {
            #expect(box.insetBy(dx: -0.001, dy: -0.001).contains(point))
        }
        // Hair and eye whites aren't part of it.
        let hair = try #require(result.regions.first { $0.kind == .hair })
        #expect(hair.outline.contains { !box.contains($0) })
    }
}

struct GuideGeometryTests {
    @Test func ovalIsCentredAndTallerThanWide() {
        let oval = GuideGeometry.oval(in: CGSize(width: 400, height: 800))
        #expect(abs(oval.midX - 200) < 0.001)
        #expect(oval.height > oval.width)
        #expect(oval.minY > 0 && oval.maxY < 800)
    }

    @Test func mapsAViewRectIntoAnAspectFilledFrame() {
        // A 3:4 frame filling a taller 1:2 view is cropped at the sides.
        let view = CGSize(width: 300, height: 600)
        let frame = CGSize(width: 600, height: 800)
        let whole = GuideGeometry.frameRect(for: CGRect(origin: .zero, size: view), viewSize: view, frameSize: frame)
        #expect(whole == CGRect(x: 100, y: 0, width: 400, height: 800))

        let centre = GuideGeometry.frameRect(for: CGRect(x: 75, y: 150, width: 150, height: 300), viewSize: view, frameSize: frame)
        #expect(centre == CGRect(x: 200, y: 200, width: 200, height: 400))
    }

    @Test func handlesAnEmptyView() {
        #expect(GuideGeometry.frameRect(for: .zero, viewSize: .zero, frameSize: CGSize(width: 10, height: 10)) == .zero)
    }
}
