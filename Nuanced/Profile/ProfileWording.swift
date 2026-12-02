import FaceScan
import ToneProfile

// The one place that turns a ToneProfile into words. ToneProfile's scores are provisional, so screens
// only ever read the strings and choices made here.

typealias DepthLevel = PersonalColorProfile.DepthLevel

/// The person's answer to "here's the depth we see".
nonisolated enum DepthChoice: String, Codable, Sendable {
    case asSeen
    case deeper
    case lighter
}

nonisolated struct DepthConfirmation: Codable, Equatable, Sendable {
    let choice: DepthChoice
    /// The step they confirmed. At either end of the scale a step further keeps the end step: the scale
    /// is open-ended there.
    let level: DepthLevel
}

nonisolated enum UndertoneReading: Equatable, Sendable {
    case stated(name: String, explanation: String)
    /// The photo can't support an undertone; nothing is guessed.
    case unclear(reason: String)
}

nonisolated struct ProfileReading: Equatable, Sendable {
    let skin: LabColor
    let depth: DepthLevel
    let deeper: DepthLevel?
    let lighter: DepthLevel?
    /// Why the depth may be off in this photo, when there's a known reason.
    let depthNote: String?
    let undertone: UndertoneReading
    /// Only when the undertone is stated: colouring is read from the same colour signal.
    let colouring: String?
}

nonisolated enum ProfileWording {
    static func reading(_ profile: PersonalColorProfile) -> ProfileReading {
        ProfileReading(
            skin: profile.skin,
            depth: profile.depth.level,
            deeper: profile.depth.deeper,
            lighter: profile.depth.lighter,
            depthNote: depthNote(profile.caveats),
            undertone: undertone(profile),
            colouring: profile.undertone.isStated ? colouring(profile.chroma.label) : nil
        )
    }

    /// The depth in words. ToneProfile calls its two lightest steps "very fair" and "fair"; those words
    /// carry a colourism history (docs/research, "Wording: use and avoid"), so they're renamed here.
    static func word(for level: DepthLevel) -> String {
        switch level {
        case .veryFair: "lightest"
        case .fair: "very light"
        default: level.name
        }
    }

    static func depthName(_ level: DepthLevel) -> String {
        capitalised(word(for: level))
    }

    private static func capitalised(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    static func confirm(_ choice: DepthChoice, for reading: ProfileReading) -> DepthConfirmation {
        let level = switch choice {
        case .asSeen: reading.depth
        case .deeper: reading.deeper ?? reading.depth
        case .lighter: reading.lighter ?? reading.depth
        }
        return DepthConfirmation(choice: choice, level: level)
    }

    static func depthAcknowledgement(_ confirmation: DepthConfirmation, from reading: ProfileReading) -> String {
        let name = word(for: confirmation.level)
        let beyondScale = confirmation.level == reading.depth
        return switch confirmation.choice {
        case .asSeen: "Noted: \(name). Recommendations will start from this depth."
        case .deeper: beyondScale ? "Noted: deeper than \(name)." : "Noted: \(name), a step deeper than the photo showed."
        case .lighter: beyondScale ? "Noted: lighter than \(name)." : "Noted: \(name), a step lighter than the photo showed."
        }
    }

    /// The label for "a step deeper/lighter", naming the step so the choice is concrete.
    static func stepLabel(_ choice: DepthChoice, for reading: ProfileReading) -> String {
        switch choice {
        case .asSeen: "That's me"
        case .deeper: reading.deeper.map { "A step deeper: \(word(for: $0))" } ?? "Deeper than this"
        case .lighter: reading.lighter.map { "A step lighter: \(word(for: $0))" } ?? "Lighter than this"
        }
    }

    static func undertone(_ profile: PersonalColorProfile) -> UndertoneReading {
        guard profile.undertone.isStated else { return .unclear(reason: unclearReason(profile.caveats)) }
        let family = profile.undertone.family
        var name = capitalised(family.name)
        if profile.oliveLean == .slight { name += ", with a slight olive lean" }
        let explanation = switch family {
        case .cool: "Your skin leans pink or rosy underneath."
        case .neutralCool: "Between neutral and a pink lean."
        case .neutral: "Neither clearly pink nor clearly golden."
        case .neutralWarm: "Between neutral and a golden lean."
        case .warm: "Your skin leans golden underneath."
        case .olive: "A soft green or grey cast underneath, its own family rather than warm or cool."
        }
        return .stated(name: name, explanation: explanation)
    }

    static func colouring(_ label: PersonalColorProfile.ChromaLabel) -> String {
        switch label {
        case .muted: "Soft, muted colouring"
        case .slightlyMuted: "Slightly soft colouring"
        case .balanced: "Moderate colouring"
        case .slightlyClear: "Slightly vivid colouring"
        case .clear: "Clear, vivid colouring"
        }
    }

    /// Contrast worth pointing out on the photo: clearly high or low, and from readings the photo
    /// supports. `nil` for medium or untrusted contrast.
    static func notableContrast(_ profile: PersonalColorProfile) -> (isHigh: Bool, hair: Bool, eyes: Bool)? {
        guard let contrast = profile.contrast, profile.confidence.contrast?.level != .low, contrast.level != .medium else {
            return nil
        }
        return (contrast.level == .high, contrast.skinToHair != nil, contrast.skinToEyes != nil)
    }

    /// Short words for the portrait: "medium-deep · warm undertone · soft colouring". When they said the
    /// undertone isn't theirs (`undertoneAgreed == false`), it's left out, and so is the colouring read
    /// from the same colour signal.
    static func portraitWords(_ profile: PersonalColorProfile, depth: DepthLevel, undertoneAgreed: Bool?) -> [String] {
        var words = ["\(word(for: depth)) skin"]
        if profile.undertone.isStated, undertoneAgreed != false {
            words.append("\(profile.undertone.family.name) undertone")
            if profile.oliveLean == .slight { words.append("slight olive lean") }
            words.append(colouring(profile.chroma.label).lowercased())
        }
        if let contrast = profile.contrast, profile.confidence.contrast?.level != .low {
            words.append("\(contrast.level.rawValue) contrast")
        }
        return words
    }

    /// The first caveat that explains a missing undertone, most specific first. A gap in the colour model
    /// is named as ours, never as something about the person's skin.
    static func unclearReason(_ caveats: [PersonalColorProfile.Caveat]) -> String {
        let order: [(PersonalColorProfile.Caveat, String)] = [
            (.colorCast, "Coloured light in this photo hides your undertone."),
            (.washedOut, "The colours in this photo look washed out."),
            (.underexposed, "The photo is too dim to read your undertone."),
            (.clippedHighlights, "Bright light washed out part of the photo."),
            (.clippedShadows, "Part of the photo is lost in shadow."),
            (.unevenLighting, "One side of your face is lit more than the other."),
            (.lightingNotChecked, "We couldn't check the light in this photo; that needs the whites of your eyes clearly visible."),
            (.partialSkin, "Only part of your skin could be measured."),
            (.headTurned, "Your head is turned, so the light falls unevenly."),
            (.faceTooSmall, "Your face is small in the photo."),
            (.multipleFaces, "There's more than one face in the photo."),
            (.outsideReference, "Our colour model doesn't cover your depth well yet. That's a gap on our side, not anything about your skin."),
        ]
        return order.first { caveats.contains($0.0) }?.1 ?? "The lighting in this photo made it unclear."
    }

    /// Why depth may read off in this photo; `nil` when nothing specific applies.
    static func depthNote(_ caveats: [PersonalColorProfile.Caveat]) -> String? {
        if caveats.contains(.underexposed) { return "This photo is dim, so your skin may read deeper than it is." }
        if caveats.contains(.clippedHighlights) { return "Bright light in this photo may make your skin read lighter than it is." }
        if caveats.contains(.unevenLighting) { return "The light is uneven in this photo, so the depth is less certain." }
        return nil
    }

    /// Every case comes with a retake: the profile screen offers "Scan again", never an empty profile.
    static func failure(_ error: any Error, issues: [QualityIssue]) -> (title: String, message: String) {
        switch error {
        case ToneProfileError.noColor:
            ("Use a colour photo", "This photo is black and white, so colours can't be read from it.")
        case ToneProfileError.skinNotMeasured:
            ("Your skin couldn't be measured", UnmeasuredReason.skin(issues: issues))
        default:
            ("Your profile couldn't be built", "Please scan again with the same or a different photo.")
        }
    }
}
