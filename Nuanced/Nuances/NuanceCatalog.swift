/// Everything the person can tell us, in their words, and what each answer records.
///
/// Wording follows docs/research/nuances-features-experience.md ("Wording: use and avoid"): a nuance is a
/// feature to plan around, never a flaw or a diagnosis. Texture is only ever asked about, never detected.
/// Acknowledgements promise only what the Recs package's `NuanceRules` actually checks; nuances it has no
/// rule for yet are simply kept for recommendations.
nonisolated struct NuanceOption: Identifiable, Hashable, Sendable {
    let id: String
    /// What the person taps, in their own voice.
    let label: String
    let symbol: String
    let nuance: Nuance
    /// Shown as soon as it's chosen, so the answer visibly does something.
    let acknowledgement: String
}

nonisolated enum Acknowledgement {
    static let kept = "Noted. It's saved with your profile for recommendations to use."

    static func flags(_ what: String) -> String { "Noted. Recommendations will flag \(what)." }
}

/// The parts of the face the person can touch, plus the face as a whole.
nonisolated enum FaceArea: String, CaseIterable, Identifiable, Sendable {
    case underEyes, cheeks, forehead, lips, aroundMouth, overall

    var id: String { rawValue }

    var nuanceArea: NuanceArea {
        switch self {
        case .underEyes: .underEye
        case .cheeks: .cheeks
        case .forehead: .forehead
        case .lips: .lips
        case .aroundMouth: .aroundMouth
        case .overall: .overall
        }
    }

    /// The pin's label.
    var name: String {
        switch self {
        case .underEyes: "Under-eyes"
        case .cheeks: "Cheeks"
        case .forehead: "Forehead"
        case .lips: "Lips"
        case .aroundMouth: "Around mouth"
        case .overall: "My whole face"
        }
    }

    /// The card's heading.
    var title: String {
        switch self {
        case .underEyes: "Under your eyes"
        case .cheeks: "Your cheeks"
        case .forehead: "Your forehead"
        case .lips: "Your lips"
        case .aroundMouth: "Around your mouth"
        case .overall: "Your skin overall"
        }
    }

    var options: [NuanceOption] {
        func option(_ id: String, _ label: String, _ symbol: String, _ kind: NuanceKind, detail: String? = nil, _ ack: String) -> NuanceOption {
            NuanceOption(
                id: "\(rawValue).\(id)", label: label, symbol: symbol,
                nuance: Nuance(kind: kind, area: nuanceArea, source: .user, detail: detail), acknowledgement: ack
            )
        }
        switch self {
        case .underEyes:
            return [
                option("deeper", "Deeper tone here", "circle.lefthalf.filled", .underEyeDarkness,
                       Acknowledgement.flags("sheer concealers that may not even this out on their own")),
                option("creasing", "Concealer settles into lines", "water.waves", .fineLines,
                       Acknowledgement.flags("thick or drying concealers that can settle into lines under your eyes")),
                option("dry", "Dry here", "drop", .dryness,
                       Acknowledgement.flags("drying formulas and powders that can cling under your eyes")),
            ]
        case .cheeks:
            return [
                option("marks", "Marks or dark spots", "circle.dotted", .darkSpots, Acknowledgement.kept),
                option("texture", "Texture or scarring", "circle.grid.3x3", .textureOrScarring,
                       Acknowledgement.flags("shimmer and finishes that make texture more visible")),
                option("dry", "Dry patches", "drop", .dryness,
                       Acknowledgement.flags("drying formulas and powders that can cling to dry patches")),
            ]
        case .forehead:
            return [
                option("deeper", "Deeper tone here", "circle.lefthalf.filled", .unevenTone, Acknowledgement.kept),
                option("lines", "Lines here", "line.3.horizontal", .fineLines,
                       Acknowledgement.flags("thick or drying formulas that can settle into lines on your forehead")),
                option("shine", "Gets shiny by midday", "sparkle", .other, detail: "Forehead gets shiny by midday", Acknowledgement.kept),
            ]
        case .lips:
            return [
                option("twoTone", "My top lip is deeper", "circle.lefthalf.filled", .twoToneLips,
                       Acknowledgement.flags("sheer lip colours that let both tones show")),
                option("outline", "Deeper outline, lighter centre", "circle.dashed", .other,
                       detail: "Lip outline is deeper than the centre", Acknowledgement.kept),
                option("dry", "Dry or lined lips", "drop", .dryness,
                       Acknowledgement.flags("matte formulas that can feel tight on dry lips")),
            ]
        case .aroundMouth:
            return [
                option("deeper", "Deeper tone around my mouth", "circle.lefthalf.filled", .darknessAroundMouth, Acknowledgement.kept),
                option("lines", "Lines when I smile", "line.3.horizontal", .fineLines,
                       Acknowledgement.flags("thick or drying formulas that can settle into lines around your mouth")),
                option("dry", "Dry here", "drop", .dryness,
                       Acknowledgement.flags("drying formulas and powders that can cling around your mouth")),
            ]
        case .overall:
            return [
                option("tones", "More than one tone across my face", "circle.lefthalf.filled", .unevenTone, Acknowledgement.kept),
                option("dry", "Dry skin", "drop", .dryness,
                       Acknowledgement.flags("drying formulas and powders that can cling to dry skin")),
                option("texture", "Texture or scarring", "circle.grid.3x3", .textureOrScarring,
                       Acknowledgement.flags("shimmer and finishes that make texture more visible")),
            ]
        }
    }
}

nonisolated enum NuanceCatalog {
    /// Examples under "What does makeup never get right for you?". Only these are turned into nuances;
    /// free text is stored as written and never interpreted.
    static let chips: [NuanceOption] = [
        chip("orange", "Foundation turns orange", detail: "Foundation turns orange on me"),
        chip("chalky", "Nudes look chalky on me", detail: "Nude lip colours look chalky on me"),
        chip("blush", "Blush disappears", detail: "Blush disappears on me"),
        chip("grey", "Concealer looks grey", detail: "Concealer looks grey on me"),
        chip("shade", "My shade is never stocked", detail: "My shade is rarely stocked"),
        NuanceOption(
            id: "chip.twoTone", label: "Lipstick shows two colours", symbol: "circle.lefthalf.filled",
            nuance: Nuance(kind: .twoToneLips, area: .lips, source: .user),
            acknowledgement: Acknowledgement.flags("sheer lip colours that let both tones show")
        ),
    ]

    private static func chip(_ id: String, _ label: String, detail: String) -> NuanceOption {
        NuanceOption(
            id: "chip.\(id)", label: label, symbol: "quote.bubble",
            nuance: Nuance(kind: .other, source: .user, detail: detail), acknowledgement: Acknowledgement.kept
        )
    }

    /// How a nuance reads on the portrait card: plain, neutral, from the person's side.
    static func portraitLine(for nuance: Nuance) -> String {
        if nuance.kind == .other, let detail = nuance.detail { return detail }
        let place: String = switch nuance.area {
        case NuanceArea.underEye?: " under the eyes"
        case NuanceArea.cheeks?: " on the cheeks"
        case NuanceArea.forehead?: " on the forehead"
        case NuanceArea.lips?: " on the lips"
        case NuanceArea.aroundMouth?: " around the mouth"
        default: ""
        }
        return switch nuance.kind {
        case .twoToneLips: "Two-tone lips: the top lip is deeper"
        case .underEyeDarkness: "Deeper tone under the eyes"
        case .darknessAroundMouth: "Deeper tone around the mouth"
        case .unevenTone: nuance.area == .forehead ? "A deeper tone on the forehead" : "More than one tone across the face"
        case .fineLines: nuance.area == .underEye ? "Concealer settles into lines under the eyes" : "Fine lines\(place)"
        case .dryness: "Dryness\(place)"
        case .visiblePores: "Visible pores\(place)"
        case .textureOrScarring: "Texture or scarring\(place)"
        case .darkSpots: "Marks or dark spots\(place)"
        default: "Something else\(place)"
        }
    }
}
