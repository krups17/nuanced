import Foundation
import Testing
@testable import FaceScan

@Suite struct SamplingTests {
    let config = FaceScanConfiguration()

    @Test func medians() {
        #expect(RobustStatistics.median([3, 1, 2]) == 2)
        #expect(RobustStatistics.median([4, 1, 3, 2]) == 2.5)
        #expect(RobustStatistics.median([]) == 0)
    }

    @Test func uniformRegionGivesItsExactColor() throws {
        let c = LabColor(l: 40, a: 15, b: 20)
        let reading = try #require(RobustStatistics.reading(Array(repeating: c, count: 100), configuration: config))
        #expect(reading.lab == c && reading.spread == 0 && reading.sampleCount == 100 && reading.hex == c.hex)
    }

    @Test func tooFewPixelsGiveNoReading() {
        #expect(RobustStatistics.reading(Array(repeating: LabColor(l: 50, a: 0, b: 0), count: config.minRegionSamples - 1),
                                         configuration: config) == nil)
    }

    /// Deterministic spread of ±2 around a centre, so the test needs no random numbers.
    func cluster(_ c: LabColor, count: Int) -> [LabColor] {
        (0..<count).map { i in
            let t = Double(i) * 2.399963
            return LabColor(l: c.l + 2 * cos(t), a: c.a + 2 * sin(t), b: c.b + 2 * cos(t * 0.5))
        }
    }

    @Test(arguments: [LabColor(l: 22, a: 12, b: 14), LabColor(l: 82, a: 9, b: 12)])
    func outliersAreRejectedRelativeToTheRegion(skin: LabColor) throws {
        // 70% skin, 30% eyebrow hairs and specular glints.
        let pixels = cluster(skin, count: 700)
            + Array(repeating: LabColor(l: 8, a: 1, b: 1), count: 150)
            + Array(repeating: LabColor(l: 97, a: 0, b: 2), count: 150)
        let reading = try #require(RobustStatistics.reading(pixels, configuration: config))
        #expect(reading.lab.distance(to: skin) < 1, "got \(reading.lab)")
        #expect(reading.sampleCount == 700, "every skin pixel kept, every outlier dropped, on any skin depth")
    }

    static let skinDepths = [RGB(hex: "#3B2219"), RGB(hex: "#5A3A2C"), RGB(hex: "#B07A5C"), RGB(hex: "#F2D6C9")]

    /// Noisy pixels of one surface, as 8-bit sRGB would deliver them.
    func noisyRegion(_ color: RGB, count: Int, sigma: Double, seed: UInt64) -> [LabColor] {
        var noise = SeededNoise(seed: seed)
        return (0..<count).map { _ in noise.noisy(color, sigma: sigma).lab }
    }

    @Test(arguments: skinDepths)
    func shineFilterLeavesAShineFreeRegionAlone(skin: RGB) throws {
        let pixels = noisyRegion(skin, count: 3000, sigma: 4, seed: 7)
        let kept = RobustStatistics.withoutShine(pixels, configuration: config)
        #expect(Double(kept.count) >= 0.98 * Double(pixels.count), "kept \(kept.count) of \(pixels.count)")
        let reading = try #require(RobustStatistics.reading(kept, configuration: config))
        #expect(reading.lab.distance(to: skin.lab) < 0.3, "got \(reading.lab), truth \(skin.lab)")
    }

    @Test(arguments: skinDepths, [0.3, 0.6])
    func sheenIsRemovedOnAnySkinDepth(skin: RGB, sheenFraction: Double) throws {
        // A continuous sheen: increasing amounts of white light added in linear light, the same
        // absolute amounts on every skin depth.
        let total = 2000, sheenCount = Int(Double(total) * sheenFraction)
        var noise = SeededNoise(seed: 11)
        let diffuse = (0..<(total - sheenCount)).map { _ in noise.noisy(skin, sigma: 2).lab }
        let sheen = (0..<sheenCount).map { i -> LabColor in
            let amount = 0.01 + 0.08 * Double(i) / Double(sheenCount)
            let p = noise.noisy(skin, sigma: 2)
            let lin = [p.r, p.g, p.b].map { min(1, ColorMath.linearize(Double($0) / 255) + amount) }
            return ColorMath.lab(linearRed: lin[0], green: lin[1], blue: lin[2])
        }
        let pixels = diffuse + sheen
        let plain = try #require(RobustStatistics.reading(pixels, configuration: config))
        let filtered = try #require(RobustStatistics.reading(RobustStatistics.withoutShine(pixels, configuration: config),
                                                             configuration: config))
        let message: Comment = "filtered \(filtered.lab) dE \(filtered.lab.distance(to: skin.lab)), plain \(plain.lab) dE \(plain.lab.distance(to: skin.lab)), truth \(skin.lab), kept \(RobustStatistics.withoutShine(pixels, configuration: config).count)/\(pixels.count)"
        // On fair skin the faintest sheen barely changes saturation, so it can't be told from skin and
        // leaves about 1 ΔE at 60% coverage; on deeper skin the filter removes most of a larger error.
        #expect(filtered.lab.distance(to: skin.lab) < 1.2, message)
        #expect(filtered.lab.distance(to: skin.lab) <= plain.lab.distance(to: skin.lab) + 0.1, message)
        if plain.lab.distance(to: skin.lab) > 2 {
            #expect(filtered.lab.distance(to: skin.lab) < plain.lab.distance(to: skin.lab) / 2, message)
        }
    }

    /// The lit cheek carries a faint sheen (up to 0.02 of white, in linear light) over 70% of it; the
    /// shaded cheek is the same skin under 1/ratio of the light.
    func cheekRatios(skin: RGB, trueRatio: Double) throws -> (measured: Double, plainMedian: Double) {
        let scanner = FaceScanner()
        var noise = SeededNoise(seed: 2)
        func pixel(_ scale: Double, _ sheen: Double) -> LabColor {
            let p = noise.noisy(skin, sigma: 2)
            let lin = [p.r, p.g, p.b].map { min(1, ColorMath.linearize(Double($0) / 255) * scale + sheen) }
            return ColorMath.lab(linearRed: lin[0], green: lin[1], blue: lin[2])
        }
        let n = 1500, sheened = n * 7 / 10
        let lit = (0..<sheened).map { pixel(1, 0.02 * Double($0) / Double(sheened)) } + (sheened..<n).map { _ in pixel(1, 0) }
        let shaded = (0..<n).map { _ in pixel(1 / trueRatio, 0) }
        let shapes = [RegionKind.leftCheek, .rightCheek, .forehead, .chin].map { RegionShape(kind: $0, outline: []) }
        let pixels = [lit, shaded, shaded, shaded].map { RegionPixels(colors: $0, total: $0.count) }
        let skinReading = try #require(scanner.measureSkin(shapes, pixels: pixels))
        let measured = try #require(scanner.cheekLuminanceRatio(skin: skinReading, shapes: shapes, pixels: pixels))
        let y = [lit, shaded].map { ColorMath.luminance(fromLightness: RobustStatistics.median($0.map(\.l))) }
        return (measured, y[0] / y[1])
    }

    @Test(arguments: skinDepths)
    func sheenOnTheLitCheekGivesTheSameLightingVerdictAtAnyDepth(skin: RGB) throws {
        let limit = FaceScanConfiguration().maxCheekLuminanceRatio
        let gentle = try cheekRatios(skin: skin, trueRatio: 1.4)
        #expect(gentle.measured <= limit, "skin \(skin): true 1.4 read as \(gentle.measured)")
        #expect(abs(gentle.measured - 1.4) < 0.15, "skin \(skin): true 1.4 read as \(gentle.measured)")
        let harsh = try cheekRatios(skin: skin, trueRatio: 2.0)
        #expect(harsh.measured > limit, "skin \(skin): true 2.0 read as \(harsh.measured)")
        if skin.lab.l < 20 {
            // What the plain median made of it: a false warning on very deep skin only.
            #expect(gentle.plainMedian > limit, "plain median \(gentle.plainMedian)")
        }
    }

    @Test func lipReadingDominatedByTeethIsRejected() throws {
        // The band is 80% teeth, so the reading comes out as tooth colour.
        let lip = RGB(hex: "#B4645E"), tooth = RGB(hex: "#E2DCCB")
        let pixels = noisyRegion(lip, count: 200, sigma: 3, seed: 3) + noisyRegion(tooth, count: 800, sigma: 3, seed: 5)
        let reading = try #require(RobustStatistics.reading(RobustStatistics.withoutShine(pixels, configuration: config), configuration: config))
        #expect(reading.lab.distance(to: tooth.lab) < 3)
        #expect(!FaceScanner.looksLikeLip(reading.lab, configuration: config))
    }

    @Test(arguments: [
        (RGB(48, 37, 36).lab, true),                  // dark, greyish pigmented lip
        (LabColor(l: 62, a: 7, b: 8), true),          // pale lip
        (LabColor(l: 32, a: 12, b: 11), true),        // deep brown upper lip
        (RGB(hex: "#B4645E").lab, true),
        (RGB(hex: "#E2DCCB").lab, false),             // teeth
        (RGB(hex: "#E0D2B0").lab, false),             // yellowish teeth
        (LabColor(l: 85, a: 3, b: 12), false),        // teeth under warm light
    ])
    func lipsAreJudgedOnTheirOwnRedness(color: LabColor, isLip: Bool) {
        #expect(FaceScanner.looksLikeLip(color, configuration: config) == isLip, "\(color)")
    }

    @Test(arguments: [RGB(hex: "#B4645E"), RGB(hex: "#CB9898"), RGB(hex: "#7A4A42")])
    func teethInALipBandAreRemoved(lip: RGB) throws {
        let tooth = RGB(hex: "#E2DCCB")
        let pixels = noisyRegion(lip, count: 550, sigma: 3, seed: 3) + noisyRegion(tooth, count: 450, sigma: 3, seed: 5)
        let kept = RobustStatistics.withoutShine(pixels, configuration: config)
        #expect(kept.allSatisfy { $0.distance(to: tooth.lab) > 15 })
        expectClose(RobustStatistics.reading(kept, configuration: config)?.lab, lip.lab, within: 0.5)
    }

    @Test func eyeWhiteCandidatesSkipLidsLashesAndIris() {
        let sclera = LabColor(l: 78, a: 1, b: 4)
        let pixels = cluster(sclera, count: 120)
            + Array(repeating: LabColor(l: 70, a: 14, b: 16), count: 60)   // light eyelid skin
            + Array(repeating: LabColor(l: 12, a: 2, b: 3), count: 60)     // lashes
            + Array(repeating: LabColor(l: 35, a: 8, b: 12), count: 60)    // iris edge
        let candidates = RobustStatistics.eyeWhiteCandidates(pixels)
        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.distance(to: sclera) < 5 })
    }

    @Test func collectSamplesOnlyInsideTheShapeAndCountsClipping() {
        // Left half dark red, right half blue, with one clipped-white and one crushed-black pixel on the left.
        let bitmap = try! SRGBBitmap(makeImage(width: 40, height: 20) { x, y in
            if x == 5 && y == 5 { return RGB(255, 255, 255) }
            if x == 6 && y == 5 { return RGB(1, 2, 0) }
            return x < 20 ? RGB(150, 30, 30) : RGB(30, 30, 150)
        }, orientation: .up)
        let shape = RegionShape(kind: .forehead, outline: [Point2(2, 2), Point2(18, 2), Point2(18, 18), Point2(2, 18)])
        let pixels = Sampler.collect(shape, in: bitmap, configuration: config)
        #expect(pixels.total == 16 * 16)
        #expect(pixels.clippedHighlights == 1 && pixels.clippedShadows == 1)
        #expect(pixels.colors.count == 16 * 16 - 2)
        #expect(pixels.colors.allSatisfy { $0 == RGB(150, 30, 30).lab })
    }

    @Test func holesAreExcluded() {
        let outer = [Point2(0, 0), Point2(10, 0), Point2(10, 10), Point2(0, 10)]
        let hole = [Point2(3, 3), Point2(7, 3), Point2(7, 7), Point2(3, 7)]
        let shape = RegionShape(kind: .leftIris, outline: outer, holes: [hole])
        #expect(shape.contains(Point2(1, 1)))
        #expect(!shape.contains(Point2(5, 5)))
        #expect(abs(shape.area - 84) < 1e-9)
    }

    @Test func clippingToAConvexPolygon() {
        let square = [Point2(0, 0), Point2(10, 0), Point2(10, 10), Point2(0, 10)]
        let clipped = Geometry.clip(square, toConvex: circlePolygon(center: Point2(10, 10), radius: 5, segments: 64))
        // A quarter of the circle lies inside the square.
        #expect(abs(abs(Geometry.signedArea(clipped)) - .pi * 25 / 4) < 0.2)
        #expect(Geometry.clip(square, toConvex: circlePolygon(center: Point2(30, 30), radius: 5)).isEmpty)
    }
}
