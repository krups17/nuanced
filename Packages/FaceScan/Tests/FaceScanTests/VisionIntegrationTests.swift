import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import FaceScan

/// Runs the real Vision pipeline on the portrait fixtures (see Fixtures/SOURCES.md).
/// Serialized: parallel test cases would block every cooperative thread inside Vision and deadlock
/// (see the note on `FaceScanner`).
@Suite(.serialized) struct VisionIntegrationTests {
    @Test(arguments: 1...Fixtures.count)
    func portraitReadsSensibly(number: Int) throws {
        let image = try Fixtures.image(number)
        let result = try FaceScanner().scan(image)

        let detection = try VisionFaceDetector.detect(in: try SRGBBitmap(image, orientation: .up), wantsPersonMask: false)
        #expect(detection.face.faceCount == 1)
        #expect(!result.issues.contains(.multipleFaces))

        let skin = try #require(result.skin)
        let lips = try #require(result.lips)
        // The lower lip: a darker, browner upper lip can legitimately have less a* than skin (portrait-1).
        #expect(lips.lower.lab.a > skin.combined.lab.a, "lower lip \(lips.lower.lab) vs skin \(skin.combined.lab)")
        #expect(result.eyes != nil, "issues: \(result.issues)")

        let mouth = try #require(result.region(.upperLip)).centroid
        let leftIris = try #require(result.region(.leftIris)).centroid
        let rightIris = try #require(result.region(.rightIris)).centroid
        #expect(leftIris.y < mouth.y && rightIris.y < mouth.y, "eyes must be above the mouth in pixel space")
        #expect(leftIris.x < mouth.x && mouth.x < rightIris.x)
        #expect(try #require(result.region(.forehead)).centroid.y < leftIris.y)
        #expect(try #require(result.region(.chin)).centroid.y > mouth.y)

        for region in result.regions {
            for p in region.outline + region.holes.flatMap({ $0 }) {
                #expect(p.x >= 0 && p.y >= 0 && p.x <= CGFloat(result.imageWidth) && p.y <= CGFloat(result.imageHeight),
                        "\(region.kind) point \(p) is outside the image")
            }
        }
    }

    struct Expected: Sendable, CustomTestStringConvertible {
        var number: Int
        var skin: LabColor, upperLip: LabColor, lowerLip: LabColor, iris: LabColor
        var hasHair: Bool
        var issues: [QualityIssue] = []
        var testDescription: String { "portrait-\(number)" }
    }

    /// Recorded with Xcode 27.2 on macOS 27.2.1. The tolerance absorbs small Vision changes between OS
    /// versions but not a real change in method. (portrait-1's chin reading moved 0.4 L* between a run
    /// on macOS 14.5 and one on macOS 27.2.1, both built with the older Command Line Tools: Swift 6.0.3,
    /// macOS 15.2 SDK.)
    static let expected: [Expected] = [
        Expected(number: 1, skin: LabColor(l: 47.8, a: 14.2, b: 19.8), upperLip: LabColor(l: 32.9, a: 13.6, b: 12.8),
                 lowerLip: LabColor(l: 45.0, a: 19.1, b: 10.6), iris: LabColor(l: 2.9, a: 2.9, b: 1.8), hasHair: false),
        Expected(number: 2, skin: LabColor(l: 72.2, a: 15.2, b: 18.8), upperLip: LabColor(l: 44.3, a: 21.0, b: 15.9),
                 lowerLip: LabColor(l: 54.4, a: 29.9, b: 17.0), iris: LabColor(l: 14.1, a: 7.5, b: 7.6), hasHair: true),
        Expected(number: 3, skin: LabColor(l: 68.9, a: 19.1, b: 26.8), upperLip: LabColor(l: 45.2, a: 20.5, b: 16.7),
                 lowerLip: LabColor(l: 62.8, a: 22.1, b: 16.2), iris: LabColor(l: 18.3, a: 4.5, b: 4.5), hasHair: true),
        Expected(number: 4, skin: LabColor(l: 77.0, a: 17.2, b: 18.2), upperLip: LabColor(l: 53.0, a: 21.3, b: 17.0),
                 lowerLip: LabColor(l: 60.0, a: 27.9, b: 16.8), iris: LabColor(l: 17.2, a: 9.2, b: 5.5), hasHair: false),
        Expected(number: 5, skin: LabColor(l: 72.4, a: 17.2, b: 28.1), upperLip: LabColor(l: 45.5, a: 29.1, b: 28.6),
                 lowerLip: LabColor(l: 51.9, a: 30.8, b: 26.1), iris: LabColor(l: 1.2, a: 2.1, b: 0.6), hasHair: true,
                 issues: [.colorCast]),
        Expected(number: 6, skin: LabColor(l: 81.2, a: 11.5, b: 9.0), upperLip: LabColor(l: 56.2, a: 17.3, b: 9.7),
                 lowerLip: LabColor(l: 63.1, a: 20.8, b: 9.3), iris: LabColor(l: 33.1, a: -1.4, b: 3.4), hasHair: true),
    ]

    @Test(arguments: expected)
    func portraitMatchesRecordedValues(_ e: Expected) throws {
        let result = try FaceScanner().scan(Fixtures.image(e.number))
        expectClose(result.skin?.combined.lab, e.skin, within: 2, "skin")
        expectClose(result.lips?.upper.lab, e.upperLip, within: 2, "upper lip")
        expectClose(result.lips?.lower.lab, e.lowerLip, within: 2, "lower lip")
        expectClose(result.eyes?.iris.lab, e.iris, within: 2, "iris")
        // portrait-1 is a shaved head and portrait-4 thin, very short hair over a receding scalp.
        #expect((result.hair != nil) == e.hasHair, "hair: \(String(describing: result.hair))")
        // portrait-1 (deepest skin, with shine on the lit cheek) must not be told its lighting is uneven.
        #expect(result.issues == e.issues)
    }

    /// A black-and-white copy (as from a Mono or Noir filter) gives no colour readings and says why.
    @Test(arguments: [1, 4, 6])
    func blackAndWhiteCopyOfAPortraitReportsNoColor(number: Int) throws {
        let grey = try #require(try SRGBBitmap(Fixtures.image(number), orientation: .up).greyscale.makeCGImage())
        let result = try FaceScanner().scan(grey)
        #expect(result.skin == nil && result.lips == nil && result.eyes == nil && result.hair == nil)
        #expect(result.issues.contains(.noColor) && result.issues.contains(.skinNotMeasurable), "\(result.issues)")
    }

    /// A sepia photo does have colour, so it isn't reported as black and white. Skin is still read (as
    /// the tint's yellow), but the tinted eye whites raise a colour cast, and lips with almost no red
    /// aren't measured, so the result isn't presented as trustworthy.
    @Test func sepiaPortraitIsFlaggedAsColorCast() throws {
        let sepia = try #require(try SRGBBitmap(Fixtures.image(3), orientation: .up).sepia.makeCGImage())
        let result = try FaceScanner().scan(sepia)
        #expect(result.issues.contains(.colorCast), "\(result.issues)")
        #expect(result.issues.contains(.lipsNotMeasurable))
        #expect(!result.issues.contains(.noColor))
    }

    @Test func failedPersonSegmentationOnlyLosesTheHairEstimate() throws {
        struct SegmentationFailure: Error {}
        let bitmap = try SRGBBitmap(Fixtures.image(3), orientation: .up)
        let detection = try VisionFaceDetector.detect(in: bitmap, wantsPersonMask: true) { _ in throw SegmentationFailure() }
        #expect(detection.personMask == nil)
        let result = try FaceScanner().measure(
            bitmap: bitmap, face: detection.face, personMask: detection.personMask, hairMask: nil, skinMask: nil
        )
        #expect(result.hair == nil)
        #expect(result.skin != nil && result.lips != nil && result.eyes != nil)
    }

    /// The synchronous scan deadlocks when this many run at once inside tasks; the async one must not.
    /// Async scans run one at a time, so the limit allows for a very busy machine (217 s was seen at a
    /// load average over 500); a deadlock never finishes.
    @Test(.timeLimit(.minutes(10)))
    func concurrentAsyncScansFinish() async throws {
        let image = try Fixtures.image(3)
        let count = ProcessInfo.processInfo.activeProcessorCount
        let results = try await withThrowingTaskGroup(of: FaceScanResult.self) { group in
            for _ in 0..<count { group.addTask { try await FaceScanner().scan(image) } }
            return try await group.reduce(into: [FaceScanResult]()) { $0.append($1) }
        }
        #expect(results.count == count)
        #expect(results.allSatisfy { $0 == results[0] })
    }

    @Test func deepestSkinReadsDarkerThanLightest() throws {
        let deep = try #require(try FaceScanner().scan(Fixtures.image(Fixtures.deepest)).skin)
        let light = try #require(try FaceScanner().scan(Fixtures.image(Fixtures.lightest)).skin)
        #expect(deep.combined.lab.l + 15 < light.combined.lab.l, "deep \(deep.combined.lab), light \(light.combined.lab)")
    }

    @Test(arguments: [CGImagePropertyOrientation.right, .left, .downMirrored])
    func rotatedPhotoWithMatchingOrientationGivesTheSameResult(orientation: CGImagePropertyOrientation) throws {
        let image = try Fixtures.image(3)
        let upright = try SRGBBitmap(image, orientation: .up)
        let stored = storedImage(fromUpright: upright, orientation: orientation)
        #expect(stored.width != image.width || orientation == .downMirrored, "the stored copy really is rotated")
        #expect(try SRGBBitmap(stored, orientation: orientation).bytes == upright.bytes)

        let expected = try FaceScanner().scan(image)
        let actual = try FaceScanner().scan(stored, orientation: orientation)
        #expect(actual.imageWidth == expected.imageWidth && actual.imageHeight == expected.imageHeight)
        #expect(actual.issues == expected.issues)
        expectClose(actual.skin?.combined.lab, try #require(expected.skin).combined.lab)
        expectClose(actual.lips?.upper.lab, try #require(expected.lips).upper.lab)
        expectClose(actual.lips?.lower.lab, try #require(expected.lips).lower.lab)
        expectClose(actual.eyes?.iris.lab, try #require(expected.eyes).iris.lab)
        #expect((actual.hair == nil) == (expected.hair == nil))
        #expect(actual.regions.map(\.kind) == expected.regions.map(\.kind))
        for (a, e) in zip(actual.regions, expected.regions) {
            #expect(a.outline.count == e.outline.count)
            for (p, q) in zip(a.outline, e.outline) {
                #expect(abs(p.x - q.x) <= 0.5 && abs(p.y - q.y) <= 0.5, "\(a.kind): \(p) vs \(q)")
            }
        }
    }

    @Test func suppliedMasksAtAnotherResolutionAreUsed() throws {
        let image = try Fixtures.image(3)
        func grayImage(_ value: UInt8) throws -> CGImage {
            let ctx = try #require(CGContext(data: nil, width: image.width / 2, height: image.height / 2, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            ctx.setFillColor(gray: CGFloat(value) / 255, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
            return try #require(ctx.makeImage())
        }
        let result = try FaceScanner().scan(image, masks: FaceScanMasks(hair: grayImage(255), skin: grayImage(0)))
        #expect(result.hair?.source == .suppliedMask)
        #expect(result.skin == nil)
        #expect(result.issues.contains(.skinNotMeasurable))
    }

    @Test func sameInputSameOutput() throws {
        let image = try Fixtures.image(2)
        #expect(try FaceScanner().scan(image) == FaceScanner().scan(image))
    }

    @Test func noFaceIsAnError() {
        let blank = makeImage(width: 200, height: 160) { x, _ in RGB(UInt8(60 + x / 4), 90, 120) }
        #expect(throws: FaceScanError.noFaceFound) { try FaceScanner().scan(blank) }
    }

    @Test func resultRoundTripsThroughJSON() throws {
        let result = try FaceScanner().scan(Fixtures.image(4))
        let data = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(FaceScanResult.self, from: data) == result)
    }

    @Test func annotatorAddsAPanelBesideThePhoto() throws {
        let image = try Fixtures.image(5)
        let result = try FaceScanner().scan(image)
        let annotated = try FaceScanAnnotator.annotate(image, result: result)
        #expect(annotated.width > image.width)
        #expect(annotated.height >= image.height)
    }
}
