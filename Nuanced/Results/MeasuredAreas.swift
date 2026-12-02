import CoreGraphics
import FaceScan

/// Which sampled regions to outline on the photo, and how to frame them.
nonisolated enum MeasuredAreas {
    struct Outline: Equatable {
        let region: ScanRegion
        /// Measured but left out of the skin colour because it disagreed with the other areas.
        let isExcluded: Bool
    }

    /// Only areas that produced a colour on screen. Eye whites are skipped: they are sampled for
    /// photo-quality checks, not shown as a colour.
    static func outlines(for result: FaceScanResult) -> [Outline] {
        let skinRegions = Dictionary(
            (result.skin?.regions ?? []).map { ($0.region, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return result.regions.compactMap { region in
            let shown: Bool
            var excluded = false
            switch region.kind {
            case .leftCheek, .rightCheek, .forehead, .chin:
                guard let reading = skinRegions[region.kind], reading.reading != nil else { return nil }
                shown = true
                excluded = !reading.isIncluded
            case .upperLip, .lowerLip: shown = result.lips != nil
            case .leftIris: shown = result.eyes?.left != nil
            case .rightIris: shown = result.eyes?.right != nil
            case .hair: shown = result.hair != nil
            case .leftEyeWhite, .rightEyeWhite: shown = false
            case .leftUnderEye, .rightUnderEye, .aboveLip, .leftMouthCorner, .rightMouthCorner, .belowLip,
                 .leftLowerCheek, .rightLowerCheek: shown = false
            }
            return shown && !region.outline.isEmpty ? Outline(region: region, isExcluded: excluded) : nil
        }
    }

    /// What VoiceOver says for the photo, e.g. "Your photo, with the measured areas outlined:
    /// cheeks, forehead, chin, lips and eyes." Just "Your photo." once the outlines are hidden.
    static func spokenSummary(_ outlines: [Outline], showingOutlines: Bool = true) -> String {
        guard showingOutlines else { return "Your photo." }
        let kinds = outlines.map(\.region.kind)
        func count(_ matching: Set<RegionKind>) -> Int { kinds.filter(matching.contains).count }
        var parts: [String] = []
        switch count([.leftCheek, .rightCheek]) {
        case 0: break
        case 1: parts.append("one cheek")
        default: parts.append("cheeks")
        }
        if kinds.contains(.forehead) { parts.append("forehead") }
        if kinds.contains(.chin) { parts.append("chin") }
        if count([.upperLip, .lowerLip]) > 0 { parts.append("lips") }
        switch count([.leftIris, .rightIris]) {
        case 0: break
        case 1: parts.append("one eye")
        default: parts.append("eyes")
        }
        if kinds.contains(.hair) { parts.append("hair") }

        guard !parts.isEmpty else { return "Your photo." }
        return "Your photo, with the measured areas outlined: \(ResultsCopy.naturalList(parts))."
    }

    /// The part of the photo to show, in whole pixels inside the image: the outlined areas plus a
    /// margin, at `aspect` (width ÷ height) when the photo allows it. Outlines are never cut off, so
    /// a tall face-and-hair on a narrow photo gets a taller crop instead. The whole image when
    /// nothing is outlined.
    static func crop(around outlines: [Outline], imageSize: CGSize, aspect: CGFloat, margin: CGFloat = 0.3) -> CGRect {
        let full = CGRect(origin: .zero, size: imageSize).integral
        let points = outlines.flatMap(\.region.outline)
        guard let first = points.first, full.width >= 1, full.height >= 1, aspect > 0 else { return full }
        var bounds = CGRect(origin: first, size: .zero)
        for point in points.dropFirst() {
            bounds = bounds.union(CGRect(origin: point, size: .zero))
        }
        let extent = max(bounds.width, bounds.height)

        let pad = margin * extent
        var width = bounds.width + 2 * pad
        var height = bounds.height + 2 * pad
        if width / height < aspect { width = height * aspect } else { height = width / aspect }
        let fit = min(1, full.width / width, full.height / height)
        width *= fit
        height *= fit
        let x = min(max(bounds.midX - width / 2, 0), full.width - width)
        let y = min(max(bounds.midY - height / 2, 0), full.height - height)

        // Keep a sliver of margin so outline strokes at the edge aren't clipped.
        let required = bounds.insetBy(dx: -0.04 * extent, dy: -0.04 * extent)
        return CGRect(x: x, y: y, width: width, height: height).union(required).integral.intersection(full)
    }
}
