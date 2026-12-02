import FaceScan

/// Sentences on the results screen that depend on what was measured.
nonisolated enum ResultsCopy {
    /// Left and right are the viewer's, as in the photo, because a selfie may or may not be mirrored.
    static func areaName(_ kind: RegionKind) -> String {
        switch kind {
        case .leftCheek: "Left cheek (in photo)"
        case .rightCheek: "Right cheek (in photo)"
        case .forehead: "Forehead"
        case .chin: "Chin"
        case .upperLip: "Upper lip"
        case .lowerLip: "Lower lip"
        case .leftIris: "Left eye (in photo)"
        case .rightIris: "Right eye (in photo)"
        case .leftEyeWhite: "Left eye white (in photo)"
        case .rightEyeWhite: "Right eye white (in photo)"
        case .hair: "Hair"
        case .leftUnderEye: "Under left eye (in photo)"
        case .rightUnderEye: "Under right eye (in photo)"
        case .aboveLip: "Above the lips"
        case .leftMouthCorner: "Left corner of the mouth (in photo)"
        case .rightMouthCorner: "Right corner of the mouth (in photo)"
        case .belowLip: "Below the lips"
        case .leftLowerCheek: "Lower left cheek (in photo)"
        case .rightLowerCheek: "Lower right cheek (in photo)"
        }
    }

    /// `nil` when nothing was measured, so there's nothing outlined to explain.
    static func photoFooter(_ outlines: [MeasuredAreas.Outline]) -> String? {
        guard !outlines.isEmpty else { return nil }
        let base = "Outlines show where each colour was measured."
        return outlines.contains(where: \.isExcluded)
            ? base + " Dashed areas weren't counted in your skin colour."
            : base
    }

    /// Under the retake tips; `nil` when no colour was measured, since there's nothing to be "off".
    static func retakeFooter(_ outlines: [MeasuredAreas.Outline]) -> String? {
        outlines.isEmpty ? nil : "These colours may be a little off until you scan again."
    }

    /// e.g. "Combined from your cheeks and forehead. Your chin looked different from the rest, for
    /// example because of hair, a beard or glasses, so it wasn't counted."
    static func skinFooter(_ skin: SkinReading) -> String {
        let measured = skin.regions.filter { $0.reading != nil }
        let included = measured.filter(\.isIncluded).map(\.region)
        let excluded = measured.filter { !$0.isIncluded }.map(\.region)
        var text = "Combined from your \(listOfAreas(included, groupingCheeks: true))."
        if !excluded.isEmpty {
            let verb = excluded.count == 1 ? "it wasn't" : "they weren't"
            text += " Your \(listOfAreas(excluded, groupingCheeks: false)) looked different from the rest, for example because of hair, a beard or glasses, so \(verb) counted."
        }
        return text
    }

    /// "Deeper than your lower lip", only when both lips would otherwise read as the same colour.
    static func lipNote(_ lab: LabColor, comparedWith other: LabColor, otherLip: String) -> String? {
        switch ColourName.depth(of: lab, comparedWith: other, naming: ColourName.lips) {
        case .deeper: "Deeper than your \(otherLip)"
        case .lighter: "Lighter than your \(otherLip)"
        case nil: nil
        }
    }

    static func spokenArea(_ area: SkinRegionReading) -> String {
        guard let reading = area.reading else { return "Not enough clear skin to measure" }
        var text = "\(ColourName.skin(reading.lab)), hex \(ColourName.spokenHex(reading.hex))"
        if !area.isIncluded { text += ". Not counted in your skin colour" }
        return text
    }

    /// "a", "a and b", "a, b and c".
    static func naturalList(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        let rest = items.dropLast()
        return rest.isEmpty ? last : rest.joined(separator: ", ") + " and " + last
    }

    private static func isCheek(_ kind: RegionKind) -> Bool { kind == .leftCheek || kind == .rightCheek }

    private static func listOfAreas(_ kinds: [RegionKind], groupingCheeks: Bool) -> String {
        var words: [String] = []
        if groupingCheeks {
            let cheeks = kinds.filter(isCheek).count
            if cheeks == 2 { words.append("cheeks") } else if cheeks == 1 { words.append("one cheek") }
        }
        for kind in kinds where !(groupingCheeks && isCheek(kind)) {
            words.append(areaName(kind).lowercased())
        }
        return naturalList(words)
    }
}
