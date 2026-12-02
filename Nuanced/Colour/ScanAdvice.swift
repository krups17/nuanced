import FaceScan

/// Friendly retake advice for one quality issue. Lighting advice is always about the light, never
/// about how light or deep someone's skin is.
nonisolated struct ScanAdvice: Equatable, Identifiable, Sendable {
    let issue: QualityIssue
    let symbol: String
    let title: String
    let advice: String

    var id: QualityIssue { issue }

    init(_ issue: QualityIssue) {
        self.issue = issue
        switch issue {
        case .multipleFaces:
            symbol = "person.2"
            title = "More than one face"
            advice = "The largest face was measured. For your own colours, use a photo with just you in it."
        case .faceTooSmall:
            symbol = "arrow.up.left.and.arrow.down.right"
            title = "Your face is small in the photo"
            advice = "Use a closer photo, where your face fills more of the frame."
        case .headTurned:
            symbol = "face.smiling"
            title = "Your head is turned"
            advice = "Look straight at the camera with your head level."
        case .unevenLighting:
            symbol = "circle.lefthalf.filled"
            title = "The light is uneven"
            advice = "One side of your face is lit more than the other. Face a window or lamp so the light falls evenly."
        case .clippedHighlights:
            symbol = "sun.max"
            title = "Some areas are washed out"
            advice = "Bright light has bleached parts of the photo. Move out of direct sun or away from a bare bulb."
        case .clippedShadows:
            symbol = "moon"
            title = "Some areas are lost in shadow"
            advice = "Parts of the photo are too shadowed to read. Face the light so it reaches your whole face."
        case .colorCast:
            symbol = "lightbulb"
            title = "The light is tinted"
            advice = "Coloured light shifts every colour in the photo. Daylight from a window gives the truest result."
        case .underexposed:
            symbol = "sun.min"
            title = "The photo is dim"
            advice = "The photo needs more light overall. Find a brighter spot, ideally facing a window."
        case .skinNotMeasurable:
            symbol = "person.crop.circle.badge.questionmark"
            title = "Skin couldn't be measured"
            advice = "Make sure your cheeks, forehead and chin are visible and not covered by hair or hands."
        case .eyesNotMeasurable:
            symbol = "eye.slash"
            title = "Eyes couldn't be measured"
            advice = "Keep your eyes open and look at the camera. Glasses can reflect light, so take them off if you can."
        case .lipsNotMeasurable:
            symbol = "mouth"
            title = "Lips couldn't be measured"
            advice = "Keep your lips relaxed and together, with nothing covering them."
        case .noColor:
            symbol = "circle.lefthalf.striped.horizontal"
            title = "This photo is black and white"
            advice = "Colours can't be read from a black and white photo. Choose one in full colour, with no filter."
        }
    }

    /// Tips about the photo itself. Missing skin, eye and lip readings are explained in their own
    /// sections instead (see `UnmeasuredReason`), so they aren't repeated here.
    static func retakeTips(for issues: [QualityIssue]) -> [ScanAdvice] {
        // FaceScan can list `colorCast` twice (grey skin and tinted eye whites); each tip is one row.
        var seen: Set<QualityIssue> = [.skinNotMeasurable, .eyesNotMeasurable, .lipsNotMeasurable]
        return issues.filter { seen.insert($0).inserted }.map(ScanAdvice.init)
    }
}

/// Why a feature has no reading, in plain words. Each takes the scan's issues, so the reason given
/// is one the scan actually reported.
nonisolated enum UnmeasuredReason {
    private static let blackAndWhite = "This photo is black and white, so no colour can be read from it."

    /// Photo-wide issues that also explain a missing eye reading, most specific first.
    private static let eyeCauses: [(QualityIssue, String)] = [
        (.noColor, blackAndWhite),
        (.headTurned, "Your head is turned, which hides part of your eyes."),
        (.faceTooSmall, "Your face is small in the photo, so there wasn't enough of your eyes to read."),
        (.clippedHighlights, "Bright light washed out part of the photo."),
        (.underexposed, "The photo is too dim to read eye colour."),
    ]

    static func eyes(issues: [QualityIssue]) -> String {
        eyeCauses.first { issues.contains($0.0) }?.1 ?? ScanAdvice(.eyesNotMeasurable).advice
    }

    static func lips(issues: [QualityIssue]) -> String {
        let causes: [(QualityIssue, String)] = [
            (.noColor, blackAndWhite),
            (.headTurned, "Your head is turned, which hides part of your lips."),
            (.underexposed, "The photo is too dim to read lip colour."),
            (.clippedShadows, "Your lips are lost in shadow in this photo."),
        ]
        return causes.first { issues.contains($0.0) }?.1 ?? ScanAdvice(.lipsNotMeasurable).advice
    }

    /// FaceScan leaves skin out when the light hides its colour (very pale skin under tinted light reads
    /// grey), so the light is named first; only then is it about the face being covered.
    static func skin(issues: [QualityIssue]) -> String {
        let causes: [(QualityIssue, String)] = [
            (.noColor, blackAndWhite),
            (.colorCast, "The light in this photo is tinted, so your skin's colour couldn't be read. Daylight from a window gives the truest result."),
            (.underexposed, "The photo is too dim to read your skin's colour. Find a brighter spot, ideally facing a window."),
            (.clippedHighlights, "Bright light washed out your skin in this photo. Move out of direct sun or away from a bare bulb."),
            (.headTurned, "Your head is turned, which hides part of your face."),
        ]
        return causes.first { issues.contains($0.0) }?.1 ?? ScanAdvice(.skinNotMeasurable).advice
    }

    /// The engine reports no issue for missing hair: it leaves hair out whenever it can't be told
    /// apart from skin or background, rather than guessing.
    static func hair(issues: [QualityIssue]) -> String {
        issues.contains(.noColor)
            ? blackAndWhite
            : "Hair is measured just above the forehead. Very short hair, a head covering, or hair close in colour to the background can't be measured."
    }
}
