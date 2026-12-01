import FaceScan

/// Plain descriptive names for measured colours, so no reading depends on seeing the swatch.
nonisolated enum ColourName {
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
    static func depth(of lab: LabColor, comparedWith other: LabColor) -> Depth? {
        guard describe(lab) == describe(other), abs(lab.l - other.l) >= 3 else { return nil }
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
