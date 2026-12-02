import FaceScan
import Foundation

/// Makes named, in-gamut colours, never giving two of them the same name.
struct Swatcher {
    private(set) var used: Set<String> = []

    mutating func make(_ id: String, _ color: LCh, _ family: DrapeFamily) -> DrapeColor {
        let mapped = Gamut.mapped(color)
        let hex = mapped.lab.hex
        // The swatch is exactly its hex, so what's shown and what's measured agree.
        let lab = LabColor(hex: hex) ?? mapped.lab
        let name = ColourNames.name(for: lab, avoiding: used)
        used.insert(name)
        return DrapeColor(id: id, name: name, lab: lab, hex: hex, family: family)
    }

    /// A colour given by name and hex (from the season data), kept as given.
    mutating func given(_ id: String, name: String, lab: LabColor, family: DrapeFamily) -> DrapeColor {
        used.insert(name)
        return DrapeColor(id: id, name: name, lab: lab, hex: lab.hex, family: family)
    }
}

/// The colour lists of a palette.
struct PaletteSections {
    var neutrals: [DrapeColor]
    var mainColors: [DrapeColor]
    var accents: [DrapeColor]
    var avoid: [DrapeColor]
    var lipFamilies: [DrapeColor]
    var blushFamilies: [DrapeColor]
}

/// Builds palette colours from traits. Every colour is computed in LCh from the temperature, value centre,
/// chroma and contrast, then named.
struct PaletteBuilder {
    let config: PaletteConfiguration
    let traits: Traits

    var spread: Double { config.spread(traits) }
    var chromaFactor: Double { config.chromaFactor(traits) }

    /// Names are unique across the wardrobe colours (neutrals, main colours, accents, avoid), and within
    /// lips and within blush, so a lip can share a name with a main colour.
    func sections() -> PaletteSections {
        var wardrobe = Swatcher(), lips = Swatcher(), blush = Swatcher()
        return PaletteSections(
            neutrals: neutrals(&wardrobe),
            mainColors: mainColors(&wardrobe),
            accents: accents(&wardrobe),
            avoid: avoid(&wardrobe),
            lipFamilies: lipFamilies(&lips),
            blushFamilies: blushFamilies(&blush)
        )
    }

    // MARK: Main colours

    /// The main colour for a slot, before gamut mapping.
    func main(_ slot: HueSlot) -> LCh {
        let l = min(max(traits.colourDepth + slot.lightnessOffset * spread, config.deepestMainColour), config.lightestMainColour)
        return LCh(
            l: max(l, slot.minLightness),
            c: slot.chroma * chromaFactor,
            h: slot.hues.hue(temperature: traits.t, olive: traits.olive)
        )
    }

    func mainColors(_ swatcher: inout Swatcher) -> [DrapeColor] {
        config.hueSlots.map { swatcher.make("main.\($0.id)", main($0), traits.temperatureFamily) }
    }

    // MARK: Neutrals

    func neutrals(_ swatcher: inout Swatcher) -> [DrapeColor] {
        let tint = config.neutralTint[traits.family]
        let skin = traits.skinL
        let deepL: Double = switch traits.contrastLevel {
        case .high: config.highContrastDeepNeutral
        case .medium: config.mediumContrastDeepNeutral
        case .low: config.lowContrastDeepNeutral.clamp(skin - config.lowContrastDeepNeutralBelowSkin)
        }
        let lightL: Double = switch traits.contrastLevel {
        case .high: config.highContrastLightNeutral
        case .medium: config.mediumContrastLightNeutral
        case .low: config.lowContrastLightNeutral.clamp(skin + config.lowContrastLightNeutralAboveSkin)
        }
        let earthSlot = config.slot("earth")
        let earthHue = earthSlot?.hues.hue(temperature: traits.t, olive: traits.olive) ?? tint.hue
        let earthChroma = (earthSlot?.chroma ?? 30) * config.earthNeutralChroma * chromaFactor
        let family = traits.temperatureFamily
        return [
            swatcher.make("neutral.deep", LCh(l: deepL, c: tint.chroma / 2, h: tint.hue), family),
            swatcher.make("neutral.earth", LCh(l: config.earthNeutralLightness.clamp(traits.colourDepth - config.earthNeutralBelowCentre), c: earthChroma, h: earthHue), family),
            swatcher.make("neutral.mid", LCh(l: traits.colourDepth, c: tint.chroma, h: tint.hue), family),
            swatcher.make("neutral.light", LCh(l: lightL, c: tint.chroma * 0.7, h: tint.hue), family),
            swatcher.make("neutral.coloured", config.colouredNeutral[traits.family].lch, family),
        ]
    }

    // MARK: Accents

    func accents(_ swatcher: inout Swatcher) -> [DrapeColor] {
        let family = traits.family
        let boost = config.accentChromaBoost * chromaFactor
        func slot(_ id: String) -> HueSlot { config.slot(id) ?? config.hueSlots[0] }
        func hue(_ s: HueSlot) -> Double { s.hues.hue(temperature: traits.t, olive: traits.olive) }

        let jewel = slot(config.jewelAccentSlot[family])
        let jewelL = config.jewelAccentLightness.clamp(traits.colourDepth - spread - config.jewelAccentBelowRange)

        let bright = slot(config.brightAccentSlot[family])
        let brightL = max(config.brightAccentLightness.clamp(traits.colourDepth), bright.minLightness)

        let light = slot(config.lightAccentSlot[family])
        // Pale colours are honest on deep skin when they're clear or the palette carries contrast;
        // otherwise the light accent stays a medium-light colour.
        let crisp = traits.contrastLevel == .high || traits.isClear
        let above = traits.colourDepth + spread + config.lightAccentAboveRange
        let lightL = crisp ? config.crispLightAccent.clamp(above) : min(above, config.softLightAccentHighest)
        let lightC = light.chroma * (crisp ? boost : chromaFactor * config.softLightAccentChroma)
        let temperature = traits.temperatureFamily
        return [
            swatcher.make("accent.jewel", LCh(l: jewelL, c: jewel.chroma * boost * config.jewelAccentChroma, h: hue(jewel)), temperature),
            swatcher.make("accent.bright", LCh(l: brightL, c: bright.chroma * boost * config.brightAccentChroma, h: hue(bright)), temperature),
            swatcher.make("accent.light", LCh(l: lightL, c: lightC, h: hue(light)), temperature),
        ]
    }

    // MARK: Avoid

    struct AvoidCandidate {
        var color: LCh
        var family: DrapeFamily
        /// Opposite temperature, mismatched chroma and mismatched depth together: the opener's colour.
        var isFullMismatch: Bool
    }

    /// Colours expected to fight the palette, the most clearly mismatched first: opposite temperature,
    /// opposite chroma and, for the first, mismatched depth too. Each differs from every main colour by
    /// `avoidMinHueSeparation` in hue or `avoidMinChromaSeparation` in chroma; hues are tried in order until
    /// enough do.
    func avoidCandidates(mains: [LCh]) -> [AvoidCandidate] {
        let paleSide = traits.colourDepth < config.colourDepthMidpoint
        let mismatchedL = paleSide ? config.avoidPaleLightness : config.avoidDeepLightness
        let ownL = config.avoidLightness.clamp(traits.colourDepth)
        // Soft or balanced palettes are fought by loud colours, clear ones by greyed colours.
        let loud = traits.c <= 0

        struct Raw { var h: Double; var l: Double; var family: DrapeFamily; var loud: Bool; var chroma: Double? }
        var full: [Raw] = []
        var others: [Raw] = []
        if traits.temperature == nil {
            // Undertone unknown: no temperature to oppose, so only depth and greyness are mismatched.
            let hues = config.greyedAvoidHues
            full = [Raw(h: paleSide ? hues.pale : hues.deep, l: mismatchedL, family: .neutral, loud: false)]
            others = [Raw(h: paleSide ? hues.deep : hues.pale, l: mismatchedL, family: .neutral, loud: false)]
        } else if traits.olive {
            // Oranges and bubblegum pinks fight olive's green-gold; so does an icy, blue-based pastel.
            let pink = config.oliveAvoidPink
            let orange = Raw(h: config.oliveAvoidOrangeHue, l: ownL, family: .warm, loud: true)
            let bubblegum = Raw(h: pink.hue, l: pink.lightness, family: .cool, loud: true, chroma: pink.chroma)
            let pastel = Raw(h: config.oliveAvoidPastelHue, l: config.avoidPaleLightness, family: .cool, loud: true)
            full = paleSide ? [bubblegum, orange] : [orange, bubblegum]
            others = [orange, bubblegum, pastel]
        } else {
            let opposite: [(Double, DrapeFamily)] = traits.t >= 0.25
                ? config.avoidForWarm.map { ($0, .cool) }
                : traits.t <= -0.25
                    ? config.avoidForCool.map { ($0, .warm) }
                    // Balanced colouring: the extremes on either side.
                    : zip(config.avoidForCool, config.avoidForWarm).flatMap { [($0, DrapeFamily.warm), ($1, .cool)] }
            full = opposite.map { Raw(h: $0.0, l: mismatchedL, family: $0.1, loud: loud) }
            others = opposite.map { Raw(h: $0.0, l: ownL, family: $0.1, loud: loud) }
        }

        func candidate(_ item: Raw) -> LCh? {
            let maxC = Gamut.maxChroma(l: item.l, h: item.h)
            let greyed = config.avoidGreyedChroma
            let tries = item.chroma.map { [min(maxC, $0)] }
                ?? (item.loud ? [maxC * config.avoidLoudGamutFraction, maxC] : [greyed, greyed / 2])
            return tries.lazy.map { Gamut.mapped(LCh(l: item.l, c: $0, h: item.h)) }.first { isFarFromMains($0, mains: mains) }
        }
        var result: [AvoidCandidate] = []
        var usedHues: [Double] = []
        // The fully mismatched colour leads, so it's the one the opener shows.
        for item in full {
            if let color = candidate(item) {
                result.append(AvoidCandidate(color: color, family: item.family, isFullMismatch: true))
                usedHues.append(item.h)
                break
            }
        }
        for item in others where result.count < 4 && !usedHues.contains(item.h) {
            if let color = candidate(item) {
                result.append(AvoidCandidate(color: color, family: item.family, isFullMismatch: false))
                usedHues.append(item.h)
            }
        }
        return result
    }

    func isFarFromMains(_ color: LCh, mains: [LCh]) -> Bool {
        mains.allSatisfy { m in
            // A hue angle only means something when both colours carry some chroma. One unit of margin
            // covers rounding to a hex.
            let hueApart = hueDistance(color.h, m.h) >= config.avoidMinHueSeparation + 1 && min(color.c, m.c) >= 4
            return hueApart || abs(color.c - m.c) >= config.avoidMinChromaSeparation + 1
        }
    }

    func avoid(_ swatcher: inout Swatcher) -> [DrapeColor] {
        let mains = config.hueSlots.map { Gamut.mapped(main($0)) }
        return avoidCandidates(mains: mains).enumerated().map { i, candidate in
            swatcher.make("avoid.\(i)", candidate.color, candidate.family)
        }
    }

    // MARK: Makeup

    func lipFamilies(_ swatcher: inout Swatcher) -> [DrapeColor] {
        let t = traits.t, olive = traits.olive
        let lip = traits.lipL
        let factor = chromaFactor
        let rose = config.slot("pink")?.hues ?? config.undertoneRoundHues
        let family = traits.temperatureFamily
        return [
            swatcher.make("lip.nude", LCh(l: min(max(lip + 4, 22), 80), c: config.lipNudeChroma * factor, h: config.lipNudeHues.hue(temperature: t, olive: olive)), family),
            swatcher.make("lip.rose", LCh(l: min(max(lip - 2, 26), 72), c: config.lipRoseChroma * factor, h: rose.hue(temperature: t, olive: olive)), family),
            swatcher.make("lip.red", LCh(l: min(max(lip - 8, 28), 50), c: config.lipRedChroma * factor, h: config.undertoneRoundHues.hue(temperature: t, olive: olive)), family),
            swatcher.make("lip.deep", LCh(l: min(max(lip - 20, 18), 35), c: config.lipDeepChroma * factor, h: config.lipDeepHues.hue(temperature: t, olive: olive)), family),
        ]
    }

    func blushFamilies(_ swatcher: inout Swatcher) -> [DrapeColor] {
        let l = config.blushLightness.clamp(traits.skinL - config.blushBelowSkin)
        let depthBoost = 1 + config.blushDeepSkinBoost * min(max((60 - traits.skinL) / 40, 0), 1)
        let c = config.blushChroma * chromaFactor * depthBoost
        let family = traits.temperatureFamily
        let hues = config.blushHues.map { $0.hue(temperature: traits.t, olive: traits.olive) }
        guard hues.count >= 2 else {
            return hues.enumerated().map { swatcher.make("blush.\($0)", LCh(l: l, c: c, h: $1), family) }
        }
        return [
            swatcher.make("blush.everyday", LCh(l: l, c: c, h: hues[0]), family),
            swatcher.make("blush.bold", LCh(l: l, c: c * 1.25, h: hues[1]), family),
            swatcher.make("blush.deep", LCh(l: max(l - 8, 26), c: c * 1.2, h: hues[1]), family),
        ]
    }
}
