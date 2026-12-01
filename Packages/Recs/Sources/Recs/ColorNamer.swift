import FaceScan

/// Plain-language names for colours, so no colour is shown by swatch alone (some people are colour-blind).
///
/// A rough first pass from lightness, chroma and hue angle in CIELAB. If the app grows its own namer,
/// use one namer for both.
public enum ColorNamer {
    /// For example "deep rosy brown", "light pink", "medium red".
    public static func name(for color: LabColor) -> String {
        let l = color.l, c = color.chroma, h = color.hueDegrees
        if c < 6 {
            switch l {
            case 90...: return "white"
            case 65...: return "light grey"
            case 40...: return "grey"
            case 20...: return "charcoal"
            default: return "black"
            }
        }
        // Very light colours can't carry much chroma, so a pastel pink is "pink", not "dusty rose".
        let mutedBelow: Double = l >= 75 ? 15 : 28
        return "\(lightnessWord(l)) \(c < mutedBelow ? mutedFamily(h: h, l: l) : vividFamily(h: h, l: l, c: c))"
    }

    /// The name with the hex, e.g. "deep rosy brown (#7A4A45)".
    public static func describe(_ color: LabColor) -> String {
        "\(name(for: color)) (\(color.hex))"
    }

    /// A person's skin, always named as a brown or beige. The general namer can call a muted reading
    /// "charcoal" or "grey", which is no way to describe someone's skin.
    public static func skinName(for color: LabColor) -> String {
        let lean: String =
            switch color.hueDegrees {
            case 70..<180: "golden "
            case 0..<45, 300..<360: color.chroma >= 6 ? "rosy " : ""
            default: ""
            }
        return "\(lightnessWord(color.l)) \(lean)\(color.l >= 60 ? "beige" : "brown")"
    }

    /// The skin name with the hex.
    public static func describeSkin(_ color: LabColor) -> String {
        "\(skinName(for: color)) (\(color.hex))"
    }

    private static func lightnessWord(_ l: Double) -> String {
        switch l {
        case 85...: "very light"
        case 68...: "light"
        case 48...: "medium"
        case 30...: "deep"
        default: "very deep"
        }
    }

    // Skin tones, nudes and browns live here.
    private static func mutedFamily(h: Double, l: Double) -> String {
        switch h {
        case 320..<360: l >= 55 ? "dusty pink" : "mauve"
        case 0..<35: l >= 55 ? "dusty rose" : "rosy brown"
        case 35..<55: l >= 55 ? "rosy beige" : "brown"
        case 55..<80: l >= 55 ? "beige" : "brown"
        case 80..<110: l >= 55 ? "sand" : "olive brown"
        case 110..<200: "sage green"
        case 200..<300: "grey-blue"
        default: "dusty purple"
        }
    }

    private static func vividFamily(h: Double, l: Double, c: Double) -> String {
        // CIELAB hue angles aren't spaced like colour names: sRGB blue sits near 306°, purple and magenta
        // near 328° (told apart by lightness).
        switch h {
        case 335..<355: l >= 70 ? "pink" : "fuchsia"
        case 355..<360, 0..<25: l >= 65 ? "pink" : (l < 38 ? "berry" : "red")
        case 25..<42: l >= 65 ? "salmon" : (l < 40 ? "brick red" : "red")
        case 42..<55: l >= 60 ? "coral" : (l < 45 ? "rust" : "terracotta")
        case 55..<78: c >= 55 ? "orange" : (l >= 62 ? "peach" : (l < 45 ? "warm brown" : "apricot"))
        case 78..<105: l >= 60 ? "golden yellow" : "golden brown"
        case 105..<170: "green"
        case 170..<240: "teal"
        case 240..<310: l < 25 ? "navy" : "blue"
        default: l >= 65 ? "lilac" : (l < 45 ? "purple" : "magenta")
        }
    }
}
