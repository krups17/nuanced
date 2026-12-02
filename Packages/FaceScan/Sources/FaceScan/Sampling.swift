import Foundation

/// Pixels gathered from one region, before outlier rejection.
struct RegionPixels: Sendable {
    var colors: [LabColor] = []
    /// Every pixel inside the shape (and mask), clipped or not.
    var total = 0
    var clippedHighlights = 0
    var clippedShadows = 0
    /// Image position of each colour, in the same order (empty when built by hand).
    var points: [SIMD2<Int32>] = []

    /// Each colour averaged in linear light with the region's other pixels within `radius` (a square
    /// window), so ranking pixels by lightness picks real shading rather than sensor noise. The colours
    /// unchanged when there are no positions.
    func smoothed(radius: Int) -> [LabColor] {
        guard radius > 0, points.count == colors.count, let first = points.first else { return colors }
        var lo = first, hi = first
        for p in points { lo = pointwiseMin(lo, p); hi = pointwiseMax(hi, p) }
        let width = Int(hi.x - lo.x) + 1, height = Int(hi.y - lo.y) + 1
        var grid = [Int](repeating: -1, count: width * height)
        for (i, p) in points.enumerated() { grid[Int(p.y - lo.y) * width + Int(p.x - lo.x)] = i }
        let linear = colors.map { ColorMath.linearRGB(from: $0) }
        return points.map { p in
            let cx = Int(p.x - lo.x), cy = Int(p.y - lo.y)
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for y in max(0, cy - radius)...min(height - 1, cy + radius) {
                for x in max(0, cx - radius)...min(width - 1, cx + radius) {
                    let j = grid[y * width + x]
                    guard j >= 0 else { continue }
                    r += linear[j].0; g += linear[j].1; b += linear[j].2; n += 1
                }
            }
            return ColorMath.lab(linearRed: r / n, green: g / n, blue: b / n)
        }
    }
}

enum Sampler {
    /// Collects Lab values for pixel centres inside `shape`, skipping clipped pixels (their true colour is unknown).
    static func collect(
        _ shape: RegionShape,
        in bitmap: SRGBBitmap,
        configuration: FaceScanConfiguration,
        include: (Int, Int) -> Bool = { _, _ in true }
    ) -> RegionPixels {
        var result = RegionPixels()
        guard !shape.isEmpty, let b = shape.pixelBounds(width: bitmap.width, height: bitmap.height) else { return result }
        let high = configuration.highlightClipLevel, low = configuration.shadowClipLevel
        for y in b.minY...b.maxY {
            for x in b.minX...b.maxX {
                guard shape.contains(Point2(Double(x) + 0.5, Double(y) + 0.5)), include(x, y) else { continue }
                result.total += 1
                let (r, g, bl) = bitmap.rgb(x: x, y: y)
                if r >= high || g >= high || bl >= high {
                    result.clippedHighlights += 1
                } else if r <= low && g <= low && bl <= low {
                    result.clippedShadows += 1
                } else {
                    result.colors.append(ColorMath.lab(r8: r, g8: g, b8: bl))
                    result.points.append(SIMD2(Int32(x), Int32(y)))
                }
            }
        }
        return result
    }
}

enum RobustStatistics {
    /// Median colour after dropping outliers relative to the region's own spread, so the cut is the
    /// same for every skin depth. `nil` when too few pixels survive.
    static func reading(_ colors: [LabColor], configuration: FaceScanConfiguration) -> ColorReading? {
        let kept = inliers(colors, configuration: configuration)
        guard kept.count >= configuration.minRegionSamples else { return nil }
        let center = medianColor(kept)
        return ColorReading(
            lab: center,
            hex: center.hex,
            sampleCount: kept.count,
            spread: median(kept.map { $0.distance(to: center) })
        )
    }

    /// Drops shine: pixels that are lighter than the region's typical pixel *and* well below its typical
    /// shading-invariant saturation C*/(L*+16). Shine adds the light's own near-white colour, so it does
    /// both; noise does neither consistently, so a shine-free region keeps almost every pixel.
    ///
    /// "Typical" is the densest cluster of saturation values within the more saturated half (shine and
    /// teeth only ever lower saturation), so it stays on unshone skin even when sheen covers most of
    /// the region. "Well below" means more than `shineCutoffScale` of that cluster's own spread below
    /// it, or under `shineMaxRelativeSaturation` of it. Teeth inside a lip band (light and nearly
    /// neutral) go the same way.
    static func withoutShine(_ colors: [LabColor], configuration: FaceScanConfiguration) -> [LabColor] {
        guard let reference = shineReference(colors, configuration: configuration) else { return colors }
        return colors.filter { saturation($0) >= reference.cut || $0.l <= reference.lightness }
    }

    /// The region's unshone surface, as found by `withoutShine`.
    struct ShineReference {
        /// Saturation below which a lighter-than-typical pixel counts as shine.
        var cut: Double
        /// Median L* of the typical-saturation cluster; only pixels lighter than this can be shine.
        var lightness: Double
    }

    static func shineReference(_ colors: [LabColor], configuration: FaceScanConfiguration) -> ShineReference? {
        guard colors.count >= 8 else { return nil }
        let sorted = colors.map(saturation).sorted()
        let firstStart = sorted.count / 2
        let window = min(sorted.count - firstStart, max(2, Int((Double(sorted.count) * configuration.shineReferenceFraction).rounded())))
        let lastStart = sorted.count - window
        var start = firstStart
        for i in firstStart...lastStart where sorted[i + window - 1] - sorted[i] < sorted[start + window - 1] - sorted[start] {
            start = i
        }
        let low = sorted[start], high = sorted[start + window - 1]
        // Width of the central `fraction` of a normal distribution is 2·z·σ.
        let z = inverseNormalQuantile(0.5 + Double(window) / Double(sorted.count) / 2)
        let spread = (high - low) / (2 * z)
        let typical = (low + high) / 2
        // The ratio bound catches teeth and strong shine when the region's own spread is wide (pale lips).
        let cut = max(typical - configuration.shineCutoffScale * spread, configuration.shineMaxRelativeSaturation * typical)
        let lightness = median(colors.filter { (low...high).contains(saturation($0)) }.map(\.l))
        return ShineReference(cut: cut, lightness: lightness)
    }

    /// Standard-normal quantile by bisection (only called with a handful of fixed probabilities).
    static func inverseNormalQuantile(_ p: Double) -> Double {
        var lo = -8.0, hi = 8.0
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if 0.5 * erfc(-mid / 2.0.squareRoot()) < p { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// Eye-white candidates: the lighter half, then the more neutral half of those. Vision's eye outline
    /// also covers lids, lashes and the iris edge, which are darker or more saturated than the sclera.
    static func eyeWhiteCandidates(_ colors: [LabColor]) -> [LabColor] {
        let lightCut = median(colors.map(\.l))
        let light = colors.filter { $0.l >= lightCut }
        let neutralCut = median(light.map(saturation))
        return light.filter { saturation($0) <= neutralCut }
    }

    /// C*/(L*+16): unchanged when the light on a surface gets brighter or dimmer (exact above L* ≈ 8,
    /// where Lab uses a cube root).
    static func saturation(_ c: LabColor) -> Double { c.chroma / (c.l + 16) }

    static func inliers(_ colors: [LabColor], configuration: FaceScanConfiguration) -> [LabColor] {
        guard colors.count >= configuration.minRegionSamples else { return [] }
        var kept = colors
        for _ in 0..<2 {
            let center = medianColor(kept)
            let distances = kept.map { $0.distance(to: center) }
            let cutoff = max(configuration.outlierCutoffFloor, configuration.outlierCutoffScale * median(distances))
            kept = zip(kept, distances).filter { $0.1 <= cutoff }.map(\.0)
        }
        return kept
    }

    static func medianColor(_ colors: [LabColor]) -> LabColor {
        LabColor(l: median(colors.map(\.l)), a: median(colors.map(\.a)), b: median(colors.map(\.b)))
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
