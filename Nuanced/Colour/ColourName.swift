import FaceScan
import ToneProfile

/// Plain descriptive names for measured colours, so no reading depends on seeing the swatch.
/// Use `skin` for skin and `lips` for lips; `describe` is for eyes, hair and anything else.
nonisolated enum ColourName {
    /// Skin is always a beige, tan or brown, never grey, charcoal or black, however dim or muted the
    /// photo. Its depth word comes from ToneProfile's depth scale (via `ProfileWording`), so it matches
    /// the profile, except that it tops out at "very deep": the colour name has no "extra" or "ultra".
    static func skin(_ lab: LabColor) -> String {
        let level = try? ToneProfiler().profile(ToneProfileInput(skin: lab)).depth.level
        let depth = level.map { $0 >= .veryDeep ? "very deep" : ProfileWording.word(for: $0) }
            ?? Self.depth(max(lab.l, 15))
        let hue = lab.hueDegrees
        let warmSide = hue < 100 || hue >= 330
        let tone = lab.chroma < 14 || !warmSide ? "neutral"
            : hue < 40 || hue >= 330 ? "rosy"
            : hue < 65 ? "warm"
            : "golden"
        let noun = lab.l >= 70 ? "beige" : lab.l >= 55 ? "tan" : "brown"
        return "\(depth) \(tone) \(noun)"
    }

    /// Lips use the general names, except that a dim or muted lip is a "very deep" or "muted" brown or
    /// plum, never black, charcoal or grey.
    static func lips(_ lab: LabColor) -> String {
        let muted = lab.chroma < (lab.l < 30 ? 4 : 6)
        guard lab.l < 15 || muted else { return describe(lab) }
        let hue = lab.hueDegrees
        let family = hue < 100 || hue >= 330 ? "brown" : "plum"
        return "\(depth(max(lab.l, 15)))\(muted ? " muted" : "") \(family)"
    }

    /// A lowercase name such as "medium-deep warm brown", built from depth (L*), hue family and chroma.
    ///
    /// Depth uses "deep" rather than "dark" throughout: the same words describe skin, and "deep" is
    /// the neutral term for deeper skin tones.
    static func describe(_ lab: LabColor) -> String {
        let l = lab.l, chroma = lab.chroma, hue = lab.hueDegrees

        if l < 15 {
            guard chroma >= 2 else { return "black" }
            let family = Family(hue: hue)
            return "near-black " + (family.isWarm ? "brown" : family.noun(l: l, chroma: chroma))
        }
        // Dark colours show their hue at lower chroma than light ones.
        if chroma < (l < 30 ? 4 : 6) {
            if l >= 92 { return "off-white" }
            if l < 30 { return "charcoal" }
            return "\(depth(l)) grey"
        }

        let family = Family(hue: hue)
        var words = [depth(l)]
        if family == .brown && chroma < 38 {
            words.append(chroma < 14 ? "neutral" : hue < 40 ? "rosy" : hue < 65 ? "warm" : "golden")
        } else if family == .rose && chroma < 25 {
            words.append("dusty")
        }
        words.append(family.noun(l: l, chroma: chroma))
        return words.joined(separator: " ")
    }

    enum Depth: Equatable {
        case deeper
        case lighter
    }

    /// For two colours shown together (upper and lower lip): when they get the same name, whether
    /// the first is visibly deeper or lighter, so the names alone still tell them apart. `nil` when
    /// the names already differ or the lightness gap is too small to see.
    static func depth(
        of lab: LabColor, comparedWith other: LabColor, naming name: (LabColor) -> String = describe
    ) -> Depth? {
        guard name(lab) == name(other), abs(lab.l - other.l) >= 3 else { return nil }
        return lab.l < other.l ? .deeper : .lighter
    }

    /// The hex code spelled out character by character, so VoiceOver doesn't read it as a number.
    static func spokenHex(_ hex: String) -> String {
        hex.filter { $0 != "#" }.map(String.init).joined(separator: " ")
    }

    private static func depth(_ l: Double) -> String {
        switch l {
        case ..<28: "very deep"
        case ..<42: "deep"
        case ..<55: "medium-deep"
        case ..<66: "medium"
        case ..<77: "light"
        default: "very light"
        }
    }

    /// Hue families by CIELAB hue angle. sRGB red sits near 40°, yellow near 100°, green near 135°,
    /// cyan near 195° and blue near 305°, so browns and skin tones fall between 30° and 95°.
    private enum Family {
        case rose, brown, olive, green, teal, blue, violet, mauve

        init(hue: Double) {
            switch hue {
            case 30..<95: self = .brown
            case 95..<120: self = .olive
            case 120..<200: self = .green
            case 200..<235: self = .teal
            case 235..<290: self = .blue
            case 290..<330: self = .violet
            case 330..<345: self = .mauve
            default: self = .rose
            }
        }

        var isWarm: Bool { self == .rose || self == .brown || self == .olive || self == .mauve }

        func noun(l: Double, chroma: Double) -> String {
            switch self {
            case .brown:
                if chroma >= 38 { return l < 60 ? "copper" : "peach" }
                return l >= 70 ? "beige" : l >= 55 ? "tan" : "brown"
            case .rose:
                if chroma >= 40 { return l < 65 ? "red" : "pink" }
                return l >= 70 ? "pink" : "rose"
            case .olive: return "olive"
            case .green: return "green"
            case .teal: return "teal"
            case .blue: return "blue"
            case .violet: return "violet"
            case .mauve: return l < 50 ? "plum" : "mauve"
            }
        }
    }
}
