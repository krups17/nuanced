import ToneProfile

/// Every tunable value of the draping session and palettes in one place, with the season data
/// (`seasons`, loaded from the bundled `seasons.json`). `Codable`, and decoding falls back to the default
/// for any missing key, so adding a setting doesn't break saved files.
///
/// **All defaults are provisional.** They encode colour-analysis convention (warm colours lean yellow, cool
/// ones blue; soft colouring suits muted colours, clear colouring bright ones; depth and contrast set how
/// light, deep and contrasting colours go) and first-principles colour harmony in CIELAB. None of it has
/// been validated against people's own judgements of what suits them. Hues are CIELAB hue angles in
/// degrees, lightness is L* and chroma is C*.
public struct PaletteConfiguration: Codable, Sendable, Equatable {
    /// The twelve seasons and how the session decides between them.
    public var seasons: SeasonData = .bundled

    // MARK: The person's colour depth

    /// Provisional. Before any season, the photo's palette centres on `colourDepthMidpoint + (skin L* −
    /// midpoint) × colourDepthFollow`: colours echo the person's own depth, pulled part way to the middle.
    /// Used for the opener and the drapes; a season's palette uses `SeasonDecision`'s value centres.
    public var colourDepthMidpoint: Double = 48
    public var colourDepthFollow: Double = 0.65
    /// Provisional. Half the lightness range the main colours span, by contrast level.
    public var lightnessSpread = ContrastValues(low: 14, medium: 20, high: 27)
    /// Provisional. Main colours stay between these L*.
    public var deepestMainColour: Double = 18
    public var lightestMainColour: Double = 90

    // MARK: Chroma

    /// Provisional. Colour chroma is multiplied by exp(chromaResponse × c), c on −1 (soft) ... +1 (bright).
    public var chromaResponse: Double = 0.4
    /// Provisional. Olive palettes are muted by this further factor.
    public var oliveChromaFactor: Double = 0.72

    // MARK: Main colours

    /// Provisional. One main colour per slot, its hue moved toward the palette's temperature pole.
    public var hueSlots: [HueSlot] = [
        HueSlot(id: "red", hues: TemperatureHues(cool: 10, neutral: 28, warm: 42, olive: 36), chroma: 52, lightnessOffset: -0.15),
        HueSlot(id: "pink", hues: TemperatureHues(cool: 352, neutral: 8, warm: 30, olive: 20), chroma: 42, lightnessOffset: 0.55),
        HueSlot(id: "yellow", hues: TemperatureHues(cool: 97, neutral: 90, warm: 78, olive: 92), chroma: 55, lightnessOffset: 0.9, minLightness: 75),
        HueSlot(id: "green", hues: TemperatureHues(cool: 162, neutral: 145, warm: 128, olive: 112), chroma: 42, lightnessOffset: -0.35),
        HueSlot(id: "teal", hues: TemperatureHues(cool: 222, neutral: 205, warm: 188, olive: 198), chroma: 36, lightnessOffset: 0.2),
        HueSlot(id: "blue", hues: TemperatureHues(cool: 292, neutral: 278, warm: 258, olive: 266), chroma: 45, lightnessOffset: -0.6),
        HueSlot(id: "purple", hues: TemperatureHues(cool: 302, neutral: 316, warm: 330, olive: 324), chroma: 42, lightnessOffset: -0.9),
        HueSlot(id: "earth", hues: TemperatureHues(cool: 18, neutral: 50, warm: 58, olive: 78), chroma: 26, lightnessOffset: -0.5),
    ]
    /// Provisional. Slots that can be vivid at most lightnesses, for the soft-or-bright and light-or-deep drapes.
    public var vividSlots: [String] = ["pink", "red", "teal", "blue", "purple", "green"]

    // MARK: Neutrals

    /// Provisional. The tint of neutrals (greys, beiges, near-blacks and near-whites) by family.
    public var neutralTint = PerFamily(
        cool: HueChroma(hue: 262, chroma: 4), neutralCool: HueChroma(hue: 300, chroma: 3),
        neutral: HueChroma(hue: 70, chroma: 4), neutralWarm: HueChroma(hue: 72, chroma: 8),
        warm: HueChroma(hue: 75, chroma: 12), olive: HueChroma(hue: 95, chroma: 10)
    )
    /// Provisional. The deepest neutral: near-black for high contrast, a softer deep for medium; for low
    /// contrast, `lowContrastDeepNeutralBelowSkin` L* below the skin, kept in `lowContrastDeepNeutral`.
    public var highContrastDeepNeutral: Double = 10
    public var mediumContrastDeepNeutral: Double = 18
    public var lowContrastDeepNeutralBelowSkin: Double = 30
    public var lowContrastDeepNeutral = LightnessRange(lowest: 16, highest: 45)
    /// Provisional. The lightest neutral, the same way round. Never ruled out on deep skin: high contrast
    /// gets crisp white whatever the depth.
    public var highContrastLightNeutral: Double = 97
    public var mediumContrastLightNeutral: Double = 93
    public var lowContrastLightNeutralAboveSkin: Double = 25
    public var lowContrastLightNeutral = LightnessRange(lowest: 78, highest: 93)
    /// Provisional. An earthy neutral this many L* below the palette centre, at this fraction of the earth
    /// slot's chroma.
    public var earthNeutralBelowCentre: Double = 12
    public var earthNeutralLightness = LightnessRange(lowest: 22, highest: 60)
    public var earthNeutralChroma: Double = 0.7
    /// Provisional. One coloured neutral by family: navy, chocolate or deep olive.
    public var colouredNeutral = PerFamily(
        cool: ColourTarget(lightness: 22, chroma: 24, hue: 278), neutralCool: ColourTarget(lightness: 22, chroma: 24, hue: 278),
        neutral: ColourTarget(lightness: 22, chroma: 24, hue: 278), neutralWarm: ColourTarget(lightness: 25, chroma: 18, hue: 50),
        warm: ColourTarget(lightness: 25, chroma: 18, hue: 50), olive: ColourTarget(lightness: 30, chroma: 18, hue: 100)
    )

    // MARK: Accents

    /// Provisional. Which slot each accent comes from, by family.
    public var jewelAccentSlot = PerFamily(cool: "blue", neutralCool: "purple", neutral: "green", neutralWarm: "teal", warm: "teal", olive: "teal")
    public var brightAccentSlot = PerFamily(cool: "pink", neutralCool: "pink", neutral: "red", neutralWarm: "red", warm: "red", olive: "yellow")
    public var lightAccentSlot = PerFamily(cool: "blue", neutralCool: "purple", neutral: "teal", neutralWarm: "yellow", warm: "pink", olive: "green")
    /// Provisional. Accent chroma relative to main colours.
    public var accentChromaBoost: Double = 1.3
    /// Provisional. The jewel accent sits this far below the deep end of the main colours, richer still.
    public var jewelAccentBelowRange: Double = 4
    public var jewelAccentLightness = LightnessRange(lowest: 26, highest: 45)
    public var jewelAccentChroma: Double = 1.2
    public var brightAccentLightness = LightnessRange(lowest: 40, highest: 70)
    public var brightAccentChroma: Double = 1.15
    /// Provisional. The light accent sits this far above the light end of the main colours. With high
    /// contrast or clear colouring it is a crisp pale colour (at least `crispLightAccent.lowest`); otherwise
    /// it stays a medium-light colour, at most `softLightAccentHighest`, at `softLightAccentChroma`.
    public var lightAccentAboveRange: Double = 8
    public var crispLightAccent = LightnessRange(lowest: 82, highest: 92)
    public var softLightAccentHighest: Double = 88
    public var softLightAccentChroma: Double = 0.8

    // MARK: Avoid list

    /// Provisional. Each avoid colour differs from every main colour by at least this hue angle or this
    /// chroma.
    public var avoidMinHueSeparation: Double = 25
    public var avoidMinChromaSeparation: Double = 20
    /// Provisional. Hues that fight cool and warm palettes, most telling first; later ones are tried when
    /// earlier ones sit too close to a main colour.
    public var avoidForCool: [Double] = [55, 72, 40, 85, 64, 47]
    public var avoidForWarm: [Double] = [352, 298, 245, 315, 270, 230, 335]
    /// Provisional. Olive's own avoid list: oranges, bubblegum pinks and an icy, blue-based pastel.
    public var oliveAvoidOrangeHue: Double = 62
    public var oliveAvoidPink = ColourTarget(lightness: 74, chroma: 48, hue: 354)
    public var oliveAvoidPastelHue: Double = 300
    /// Provisional. Without a known undertone only depth and greyness are mismatched: a greyed lilac
    /// (pale) and a greyed khaki (deep).
    public var greyedAvoidHues = PaleDeep(pale: 305, deep: 95)
    /// Provisional. A greyed colour's chroma (against clear colouring) and a loud one's share of the most
    /// chroma sRGB can show (against soft colouring).
    public var avoidGreyedChroma: Double = 14
    public var avoidLoudGamutFraction: Double = 0.9
    /// Provisional. A mismatched-depth colour is pale for a palette centre below `colourDepthMidpoint` and
    /// deep otherwise; the rest of the avoid list sits at the palette centre, kept in `avoidLightness`.
    public var avoidPaleLightness: Double = 86
    public var avoidDeepLightness: Double = 28
    public var avoidLightness = LightnessRange(lowest: 35, highest: 78)

    // MARK: Rounds

    /// Provisional. The warm-or-cool round shows one red in four temperatures, far enough apart to tell,
    /// at the person's colour depth kept in `undertoneRoundLightness`.
    public var undertoneRoundHues = TemperatureHues(cool: 0, neutral: 28, warm: 52, olive: 44)
    public var undertoneRoundChroma: Double = 50
    public var undertoneRoundLightness = LightnessRange(lowest: 32, highest: 55)
    /// Provisional. The olive-leaning red is this much deeper and this fraction as vivid (on top of
    /// `oliveChromaFactor`), so it reads as softened and earthy.
    public var undertoneOliveDeeper: Double = 6
    public var undertoneOliveChroma: Double = 0.8
    /// Provisional. Soft, medium and bright drapes as fractions of the chroma available at that hue and
    /// lightness (capped at `chromaRoundMaxChroma`), at the person's colour depth kept in
    /// `chromaRoundLightness`.
    public var chromaRoundFractions: [Double] = [0.3, 0.62, 1.0]
    public var chromaRoundMaxChroma: Double = 70
    public var chromaRoundLightness = LightnessRange(lowest: 30, highest: 75)
    /// Provisional. Light, medium and deep drapes: these L*, moved toward the person's colour depth by
    /// `depthRoundPersonalisation` × (colour depth − `colourDepthMidpoint`), so each person compares light
    /// and deep colours that relate to them.
    public var depthRoundLightness: [Double] = [82, 58, 30]
    public var depthRoundPersonalisation: Double = 0.3
    public var depthRoundChroma: Double = 40
    /// Provisional. The contrast round's high option is near-white (on skin below `contrastLightBelowSkin`
    /// L*) or near-black; medium and low sit these many L* from the skin, toward the high option.
    public var contrastWhite: Double = 95
    public var contrastBlack: Double = 12
    public var contrastLightBelowSkin: Double = 55
    public var contrastMediumStep: Double = 30
    public var contrastLowStep: Double = 8
    public var contrastRoundLightness = LightnessRange(lowest: 12, highest: 95)
    /// Provisional. Options in a round differ by at least this CIEDE2000 distance, so they're easy to tell
    /// apart on a phone screen.
    public var minOptionDifference: Double = 6

    // MARK: Makeup

    /// Provisional. Blush sits this many L* below the skin, kept in `blushLightness`.
    public var blushBelowSkin: Double = 12
    public var blushLightness = LightnessRange(lowest: 30, highest: 75)
    /// Provisional. An everyday and a bolder blush hue; a third blush is a deeper version of the bolder one.
    public var blushHues: [TemperatureHues] = [
        TemperatureHues(cool: 358, neutral: 15, warm: 50, olive: 20),
        TemperatureHues(cool: 345, neutral: 30, warm: 38, olive: 45),
    ]
    public var blushChroma: Double = 34
    /// Provisional. Blush needs more pigment to show on deeper skin: chroma rises by up to this fraction
    /// from skin L* 60 down to L* 20.
    public var blushDeepSkinBoost: Double = 0.4
    /// Provisional. Without a lip reading, the lips are taken to be this many L* below the skin.
    public var lipBelowSkin: Double = 8
    /// Provisional. Lip hues: a nude near the person's own lip colour and a deep shade. The rose lip uses
    /// the pink slot and the red lip `undertoneRoundHues`.
    public var lipNudeHues = TemperatureHues(cool: 15, neutral: 30, warm: 45, olive: 40)
    public var lipDeepHues = TemperatureHues(cool: 345, neutral: 10, warm: 40, olive: 22)
    public var lipNudeChroma: Double = 22
    public var lipRoseChroma: Double = 38
    public var lipRedChroma: Double = 55
    public var lipDeepChroma: Double = 32

    public init() {}

    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) throws {
            if let decoded = try c.decodeIfPresent(T.self, forKey: key) { value = decoded }
        }
        try read(.seasons, into: &seasons)
        try read(.colourDepthMidpoint, into: &colourDepthMidpoint)
        try read(.colourDepthFollow, into: &colourDepthFollow)
        try read(.lightnessSpread, into: &lightnessSpread)
        try read(.deepestMainColour, into: &deepestMainColour)
        try read(.lightestMainColour, into: &lightestMainColour)
        try read(.chromaResponse, into: &chromaResponse)
        try read(.oliveChromaFactor, into: &oliveChromaFactor)
        try read(.hueSlots, into: &hueSlots)
        try read(.vividSlots, into: &vividSlots)
        try read(.neutralTint, into: &neutralTint)
        try read(.highContrastDeepNeutral, into: &highContrastDeepNeutral)
        try read(.mediumContrastDeepNeutral, into: &mediumContrastDeepNeutral)
        try read(.lowContrastDeepNeutralBelowSkin, into: &lowContrastDeepNeutralBelowSkin)
        try read(.lowContrastDeepNeutral, into: &lowContrastDeepNeutral)
        try read(.highContrastLightNeutral, into: &highContrastLightNeutral)
        try read(.mediumContrastLightNeutral, into: &mediumContrastLightNeutral)
        try read(.lowContrastLightNeutralAboveSkin, into: &lowContrastLightNeutralAboveSkin)
        try read(.lowContrastLightNeutral, into: &lowContrastLightNeutral)
        try read(.earthNeutralBelowCentre, into: &earthNeutralBelowCentre)
        try read(.earthNeutralLightness, into: &earthNeutralLightness)
        try read(.earthNeutralChroma, into: &earthNeutralChroma)
        try read(.colouredNeutral, into: &colouredNeutral)
        try read(.jewelAccentSlot, into: &jewelAccentSlot)
        try read(.brightAccentSlot, into: &brightAccentSlot)
        try read(.lightAccentSlot, into: &lightAccentSlot)
        try read(.accentChromaBoost, into: &accentChromaBoost)
        try read(.jewelAccentBelowRange, into: &jewelAccentBelowRange)
        try read(.jewelAccentLightness, into: &jewelAccentLightness)
        try read(.jewelAccentChroma, into: &jewelAccentChroma)
        try read(.brightAccentLightness, into: &brightAccentLightness)
        try read(.brightAccentChroma, into: &brightAccentChroma)
        try read(.lightAccentAboveRange, into: &lightAccentAboveRange)
        try read(.crispLightAccent, into: &crispLightAccent)
        try read(.softLightAccentHighest, into: &softLightAccentHighest)
        try read(.softLightAccentChroma, into: &softLightAccentChroma)
        try read(.avoidMinHueSeparation, into: &avoidMinHueSeparation)
        try read(.avoidMinChromaSeparation, into: &avoidMinChromaSeparation)
        try read(.avoidForCool, into: &avoidForCool)
        try read(.avoidForWarm, into: &avoidForWarm)
        try read(.oliveAvoidOrangeHue, into: &oliveAvoidOrangeHue)
        try read(.oliveAvoidPink, into: &oliveAvoidPink)
        try read(.oliveAvoidPastelHue, into: &oliveAvoidPastelHue)
        try read(.greyedAvoidHues, into: &greyedAvoidHues)
        try read(.avoidGreyedChroma, into: &avoidGreyedChroma)
        try read(.avoidLoudGamutFraction, into: &avoidLoudGamutFraction)
        try read(.avoidPaleLightness, into: &avoidPaleLightness)
        try read(.avoidDeepLightness, into: &avoidDeepLightness)
        try read(.avoidLightness, into: &avoidLightness)
        try read(.undertoneRoundHues, into: &undertoneRoundHues)
        try read(.undertoneRoundChroma, into: &undertoneRoundChroma)
        try read(.undertoneRoundLightness, into: &undertoneRoundLightness)
        try read(.undertoneOliveDeeper, into: &undertoneOliveDeeper)
        try read(.undertoneOliveChroma, into: &undertoneOliveChroma)
        try read(.chromaRoundFractions, into: &chromaRoundFractions)
        try read(.chromaRoundMaxChroma, into: &chromaRoundMaxChroma)
        try read(.chromaRoundLightness, into: &chromaRoundLightness)
        try read(.depthRoundLightness, into: &depthRoundLightness)
        try read(.depthRoundPersonalisation, into: &depthRoundPersonalisation)
        try read(.depthRoundChroma, into: &depthRoundChroma)
        try read(.contrastWhite, into: &contrastWhite)
        try read(.contrastBlack, into: &contrastBlack)
        try read(.contrastLightBelowSkin, into: &contrastLightBelowSkin)
        try read(.contrastMediumStep, into: &contrastMediumStep)
        try read(.contrastLowStep, into: &contrastLowStep)
        try read(.contrastRoundLightness, into: &contrastRoundLightness)
        try read(.minOptionDifference, into: &minOptionDifference)
        try read(.blushBelowSkin, into: &blushBelowSkin)
        try read(.blushLightness, into: &blushLightness)
        try read(.blushHues, into: &blushHues)
        try read(.blushChroma, into: &blushChroma)
        try read(.blushDeepSkinBoost, into: &blushDeepSkinBoost)
        try read(.lipBelowSkin, into: &lipBelowSkin)
        try read(.lipNudeHues, into: &lipNudeHues)
        try read(.lipDeepHues, into: &lipDeepHues)
        try read(.lipNudeChroma, into: &lipNudeChroma)
        try read(.lipRoseChroma, into: &lipRoseChroma)
        try read(.lipRedChroma, into: &lipRedChroma)
        try read(.lipDeepChroma, into: &lipDeepChroma)
        try seasons.validate()
    }

    func slot(_ id: String) -> HueSlot? { hueSlots.first { $0.id == id } }
}

/// One main colour: a hue for each temperature pole, a base chroma and where it sits in the lightness range.
public struct HueSlot: Codable, Sendable, Equatable {
    /// Also the main colour's id suffix, e.g. "main.teal".
    public var id: String
    public var hues: TemperatureHues
    /// C* for typical chroma; scaled by the palette's chroma, then by what sRGB can show.
    public var chroma: Double
    /// Position in the lightness range: −1 its deep end, +1 its light end.
    public var lightnessOffset: Double
    /// Some hues only exist light (a deep yellow is an olive or a brown), so they never go below this L*.
    public var minLightness: Double

    public init(id: String, hues: TemperatureHues, chroma: Double, lightnessOffset: Double, minLightness: Double = 0) {
        self.id = id
        self.hues = hues
        self.chroma = chroma
        self.lightnessOffset = lightnessOffset
        self.minLightness = minLightness
    }
}

/// A hue at each temperature pole. Warm leans toward yellow (a red toward orange, a blue toward teal), cool
/// toward blue (a red toward raspberry, a yellow toward lemon); olive is a muted, slightly greened warm.
public struct TemperatureHues: Codable, Sendable, Equatable {
    public var cool: Double
    public var neutral: Double
    public var warm: Double
    public var olive: Double

    public init(cool: Double, neutral: Double, warm: Double, olive: Double) {
        self.cool = cool
        self.neutral = neutral
        self.warm = warm
        self.olive = olive
    }

    /// The hue for temperature `t` (−1 cool ... +1 warm), or the olive pole.
    func hue(temperature t: Double, olive: Bool) -> Double {
        if olive { return self.olive }
        return t >= 0 ? interpolateHue(neutral, warm, min(t, 1)) : interpolateHue(neutral, cool, min(-t, 1))
    }
}

public struct PerFamily<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var cool: Value
    public var neutralCool: Value
    public var neutral: Value
    public var neutralWarm: Value
    public var warm: Value
    public var olive: Value

    public init(cool: Value, neutralCool: Value, neutral: Value, neutralWarm: Value, warm: Value, olive: Value) {
        self.cool = cool
        self.neutralCool = neutralCool
        self.neutral = neutral
        self.neutralWarm = neutralWarm
        self.warm = warm
        self.olive = olive
    }

    public subscript(family: PersonalColorProfile.UndertoneFamily) -> Value {
        switch family {
        case .cool: cool
        case .neutralCool: neutralCool
        case .neutral: neutral
        case .neutralWarm: neutralWarm
        case .warm: warm
        case .olive: olive
        }
    }
}

public struct HueChroma: Codable, Sendable, Equatable {
    public var hue: Double
    public var chroma: Double

    public init(hue: Double, chroma: Double) {
        self.hue = hue
        self.chroma = chroma
    }
}

/// A colour as L*, C* and hue angle.
public struct ColourTarget: Codable, Sendable, Equatable {
    public var lightness: Double
    public var chroma: Double
    public var hue: Double

    public init(lightness: Double, chroma: Double, hue: Double) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    var lch: LCh { LCh(l: lightness, c: chroma, h: hue) }
}

public struct PaleDeep: Codable, Sendable, Equatable {
    public var pale: Double
    public var deep: Double

    public init(pale: Double, deep: Double) {
        self.pale = pale
        self.deep = deep
    }
}

public struct ContrastValues: Codable, Sendable, Equatable {
    public var low: Double
    public var medium: Double
    public var high: Double

    public init(low: Double, medium: Double, high: Double) {
        self.low = low
        self.medium = medium
        self.high = high
    }

    public subscript(level: PersonalColorProfile.ContrastLevel) -> Double {
        switch level {
        case .low: low
        case .medium: medium
        case .high: high
        }
    }
}

public struct LightnessRange: Codable, Sendable, Equatable {
    public var lowest: Double
    public var highest: Double

    public init(lowest: Double, highest: Double) {
        self.lowest = lowest
        self.highest = highest
    }

    func clamp(_ l: Double) -> Double { min(max(l, lowest), highest) }
}
