import FaceScan
import Foundation

/// Builds the drape rounds.
///
/// Predictions (`predictedFit` and the wording) always come from the photo's traits. The colours of the
/// soft-or-bright and light-or-deep drapes come from `drapeTraits`: in a live session, the temperature the
/// person has already chosen, as an analyst compares warm-light with warm-deep once they know you're warm.
struct RoundBuilder {
    let config: PaletteConfiguration
    /// From the photo.
    let traits: Traits
    var drapeTraits: Traits

    init(config: PaletteConfiguration, traits: Traits, drapeTraits: Traits? = nil) {
        self.config = config
        self.traits = traits
        self.drapeTraits = drapeTraits ?? traits
    }

    /// Whether the photo supports an undertone (and with it chroma and the metals).
    var isStated: Bool { traits.temperature != nil }

    /// Shown with the expected best last; rounds without a prediction keep their fixed order.
    func revealOrder(_ options: [DrapeOption]) -> [DrapeOption] {
        func rank(_ fit: DrapeFit) -> Int {
            switch fit {
            case .unflattering: 0
            case .fine: 1
            case .flattering: 2
            }
        }
        return options.enumerated()
            .sorted { rank($0.element.predictedFit) != rank($1.element.predictedFit)
                ? rank($0.element.predictedFit) < rank($1.element.predictedFit) : $0.offset < $1.offset }
            .map(\.element)
    }

    func round(_ id: String) -> DrapeRound? {
        switch id {
        case "opener": opener()
        case "undertone": undertone()
        case "chroma": chroma()
        case "depth": depth()
        case "contrast": contrast()
        case "metals": metals()
        default: nil
        }
    }

    // MARK: Opener

    /// One colour expected to fight the person's colouring, then up to three expected to suit it, all
    /// computed from the photo's own traits rather than any season.
    func opener() -> DrapeRound {
        let builder = PaletteBuilder(config: config, traits: traits)
        let palette = builder.sections()
        let fights: DrapeColor = palette.avoid.first ?? {
            var swatcher = Swatcher()
            let l = traits.colourDepth < config.colourDepthMidpoint ? config.avoidPaleLightness : config.avoidDeepLightness
            return swatcher.make("avoid.0", LCh(l: l, c: config.avoidGreyedChroma, h: config.greyedAvoidHues.pale), .neutral)
        }()
        let fightsOption = DrapeOption(
            color: recolored(fights, id: "opener.fights"), predictedFit: .unflattering, why: openerFightsWhy(fights, builder: builder)
        )

        // The best of the palette: its bright and jewel accents, then the main colours nearest the person's
        // own depth, most vivid first.
        let byDepth = palette.mainColors.sorted {
            let a = abs($0.lab.l - traits.colourDepth), b = abs($1.lab.l - traits.colourDepth)
            return a != b ? a < b : $0.lab.chroma > $1.lab.chroma
        }
        let candidates = palette.accents.filter { $0.id != "accent.light" } + byDepth
        var chosen: [DrapeColor] = []
        for color in candidates where chosen.count < 3 {
            let apart = ([fights] + chosen).allSatisfy { deltaE2000($0.lab, color.lab) >= config.minOptionDifference }
            if apart { chosen.append(color) }
        }
        let suits = chosen.enumerated().map { i, color in
            DrapeOption(color: recolored(color, id: "opener.suits.\(i + 1)"), predictedFit: .flattering, why: openerSuitsWhy(color))
        }
        return DrapeRound(
            id: "opener",
            question: "Which of these brings your face forward?",
            teaches: "Seeing a colour that fights your colouring next to ones that suit it shows what to look for: even skin, bright eyes and a face that comes forward.",
            options: [fightsOption] + suits,
            dimension: .overall
        )
    }

    private func recolored(_ color: DrapeColor, id: String) -> DrapeColor {
        DrapeColor(id: id, name: color.name, lab: color.lab, hex: color.hex, family: color.family)
    }

    private func openerFightsWhy(_ color: DrapeColor, builder: PaletteBuilder) -> String {
        let name = Wording.capitalized(color.name)
        let mainChroma = config.hueSlots.map { Gamut.mapped(builder.main($0)).c }
        let averageChroma = mainChroma.reduce(0, +) / Double(max(mainChroma.count, 1))
        var ways: [String] = []
        if isStated, traits.temperatureFamily != color.family {
            switch color.family {
            case .cool: ways.append("cooler")
            case .warm: ways.append(traits.olive ? "more orange" : "warmer")
            default: break
            }
        }
        ways.append(color.lab.chroma > averageChroma ? "louder" : "greyer")
        if color.lab.l > traits.colourDepth + 10 { ways.append("paler") }
        if color.lab.l < traits.colourDepth - 10 { ways.append("deeper") }
        if !isStated {
            return "\(name) is much \(Wording.list(ways)) than your colouring, so it may fade against you rather than frame you."
        }
        return "\(name) fights \(Wording.trait(traits.family)): it's \(Wording.list(ways)) than your colouring."
    }

    private func openerSuitsWhy(_ color: DrapeColor) -> String {
        let name = Wording.capitalized(color.name)
        guard isStated else {
            return "\(name) is a balanced colour at your depth, so it should frame your face."
        }
        let shares = switch traits.family {
        case .neutral: "is balanced like your colouring"
        case .olive: "echoes your olive tones"
        default: "shares \(Wording.trait(traits.family))"
        }
        return "\(name) \(shares) and suits your depth, so it should bring your face forward."
    }

    // MARK: Undertone

    func undertone() -> DrapeRound {
        let l = config.undertoneRoundLightness.clamp(traits.colourDepth)
        let c = config.undertoneRoundChroma * exp(config.chromaResponse * traits.c)
        let hues = config.undertoneRoundHues
        var swatcher = Swatcher()
        let olive = LCh(l: l - config.undertoneOliveDeeper, c: c * config.oliveChromaFactor * config.undertoneOliveChroma, h: hues.olive)
        let poles: [(DrapeFamily, String, LCh)] = [
            (.cool, "a cool, blue-based shade", LCh(l: l, c: c, h: hues.cool)),
            (.neutral, "a balanced shade", LCh(l: l, c: c, h: hues.neutral)),
            (.warm, "a warm, golden-based shade", LCh(l: l, c: c, h: hues.warm)),
            (.olive, "a softened, earthy shade", olive),
        ]
        let options = poles.map { family, description, lch in
            let color = swatcher.make("undertone.\(family.rawValue)", lch, family)
            let fit = isStated ? undertoneFit(family) : .fine
            return DrapeOption(color: color, predictedFit: fit, why: undertoneWhy(color, description: description, fit: fit))
        }
        return DrapeRound(
            id: "undertone",
            question: "Warm or cool?",
            teaches: isStated
                ? "Whether warm, cool, balanced or olive-leaning colours make your skin look clearest and most even."
                : "Your photo couldn't show your undertone, so there's no favourite here: your eyes decide which temperature suits you.",
            options: isStated ? revealOrder(options) : options,
            dimension: .undertone
        )
    }

    /// Colour-analysis convention: your own temperature flatters, the opposite fights, the rest are fine.
    func undertoneFit(_ option: DrapeFamily) -> DrapeFit {
        switch (traits.family, option) {
        case (.cool, .cool), (.neutralCool, .cool), (.neutralCool, .neutral), (.neutral, .neutral),
             (.neutralWarm, .neutral), (.neutralWarm, .warm), (.warm, .warm), (.olive, .olive):
            .flattering
        case (.cool, .warm), (.cool, .olive), (.neutralCool, .warm), (.neutralWarm, .cool), (.warm, .cool), (.olive, .warm):
            .unflattering
        default:
            .fine
        }
    }

    private func undertoneWhy(_ color: DrapeColor, description: String, fit: DrapeFit) -> String {
        let name = Wording.capitalized(color.name)
        guard isStated else {
            return "\(name), \(description): notice whether your skin looks clearer and more even beside it."
        }
        let trait = Wording.trait(traits.family)
        return switch fit {
        case .flattering: "\(name), \(description), echoes \(trait), so it should make your skin look clear and even."
        case .fine: "\(name), \(description), sits close enough to \(trait) to be easy to wear."
        case .unflattering: "\(name), \(description), pulls against \(trait), so it may sit on top of your skin rather than with it."
        }
    }

    // MARK: Chroma

    /// Of the vivid slots, at the drape temperature, the hue with the most chroma sRGB can show at every one
    /// of `lightnesses`.
    func vividHue(at lightnesses: [Double]) -> Double {
        let hues = config.vividSlots.compactMap { config.slot($0)?.hues.hue(temperature: drapeTraits.t, olive: drapeTraits.olive) }
        var best = hues.first ?? 0, bestChroma = -1.0
        for h in hues {
            let c = lightnesses.map { Gamut.maxChroma(l: $0, h: h) }.min() ?? 0
            if c > bestChroma { best = h; bestChroma = c }
        }
        return best
    }

    func chroma() -> DrapeRound {
        let l = config.chromaRoundLightness.clamp(traits.colourDepth)
        let h = vividHue(at: [l])
        let available = min(Gamut.maxChroma(l: l, h: h), config.chromaRoundMaxChroma)
        let levels: [DrapeFamily] = [.soft, .medium, .bright]
        let predicted = isStated ? traits.chromaLevel : nil
        var swatcher = Swatcher()
        let options = zip(levels, config.chromaRoundFractions).map { level, fraction in
            let color = swatcher.make("chroma.\(level.rawValue)", LCh(l: l, c: available * fraction, h: h), level)
            let fit = predicted.map { scaleFit(option: level, predicted: $0, scale: levels) } ?? .fine
            return DrapeOption(color: color, predictedFit: fit, why: chromaWhy(color, level: level, fit: fit, predicted: predicted))
        }
        return DrapeRound(
            id: "chroma",
            question: "Soft or bright?",
            teaches: predicted != nil
                ? "Whether your colouring is best matched by soft, blended colours or clear, bright ones."
                : "Your photo couldn't show how soft or clear your colouring is, so your eyes decide whether soft or bright colours suit you.",
            options: predicted != nil ? revealOrder(options) : options,
            dimension: .chroma
        )
    }

    /// On a three-step scale: the predicted step flatters, a neighbour is fine, the far end fights.
    func scaleFit(option: DrapeFamily, predicted: DrapeFamily, scale: [DrapeFamily]) -> DrapeFit {
        guard let i = scale.firstIndex(of: option), let j = scale.firstIndex(of: predicted) else { return .fine }
        return i == j ? .flattering : abs(i - j) == 1 ? .fine : .unflattering
    }

    private func chromaWhy(_ color: DrapeColor, level: DrapeFamily, fit: DrapeFit, predicted: DrapeFamily?) -> String {
        let name = Wording.capitalized(color.name)
        let kind = switch level {
        case .soft: "a soft, muted version"
        case .bright: "a clear, bright version"
        default: "a version between soft and bright"
        }
        guard let predicted else {
            return "\(name), \(kind): notice whether it looks in step with your skin or louder than it."
        }
        let softer = level == .soft || (level == .medium && predicted == .bright)
        return switch fit {
        case .flattering:
            switch level {
            case .soft: "\(name), \(kind), matches the gentle blend of your colouring, so it should look effortless."
            case .bright: "\(name), \(kind), matches the clarity of your colouring, so it should make your eyes stand out."
            default: "\(name), \(kind), matches your colouring, so it should look natural."
            }
        case .fine: "\(name), \(kind), is a little \(softer ? "softer" : "brighter") than your colouring but should still work."
        case .unflattering:
            softer
                ? "\(name), \(kind), is greyer than your clear colouring, so it may look faded next to you."
                : "\(name), \(kind), is louder than your soft colouring, so it may get noticed before you do."
        }
    }

    // MARK: Depth

    /// Light, medium and deep drapes, moved part way toward the person's own colour depth. The prediction
    /// comes from contrast only (`SeasonDecision.valuePrior`), never from how deep the skin is, and no depth
    /// is ever predicted to fight: which depth harmonises is for the person's eyes to say.
    func depth() -> DrapeRound {
        let shift = (traits.colourDepth - config.colourDepthMidpoint) * config.depthRoundPersonalisation
        let lightnesses = config.depthRoundLightness.map { min(max($0 + shift, 15), 92) }
        let h = vividHue(at: lightnesses)
        let levels: [DrapeFamily] = [.light, .medium, .deep]
        let c = config.depthRoundChroma * config.chromaFactor(drapeTraits)
        let predicted: DrapeFamily? = traits.contrast.map { level in
            let lean = config.seasons.decision.valuePrior[level]
            return lean < 0 ? .light : lean > 0 ? .deep : .medium
        }
        var swatcher = Swatcher()
        let options = zip(levels, lightnesses).map { level, l in
            let color = swatcher.make("depth.\(level.rawValue)", LCh(l: l, c: c, h: h), level)
            let fit: DrapeFit = predicted == level ? .flattering : .fine
            return DrapeOption(color: color, predictedFit: fit, why: depthWhy(color, level: level, predicted: predicted))
        }
        return DrapeRound(
            id: "depth",
            question: "Lighter or deeper?",
            teaches: "Whether lighter or deeper colours harmonise with you, judged against your own depth rather than anyone else's.",
            options: predicted != nil ? revealOrder(options) : options,
            dimension: .depth
        )
    }

    private func depthWhy(_ color: DrapeColor, level: DrapeFamily, predicted: DrapeFamily?) -> String {
        let name = Wording.capitalized(color.name)
        let kind = switch level {
        case .light: "a lighter colour for your depth"
        case .deep: "a deeper colour for your depth"
        default: "a colour close to your own depth"
        }
        guard let predicted, predicted == level else {
            return "\(name), \(kind): notice whether it lights up your face or takes over."
        }
        let because = switch level {
        case .light: "your soft contrast suggests lighter colours"
        case .deep: "your strong contrast suggests deeper colours"
        default: "your contrast sits in the middle"
        }
        return "\(name), \(kind), is our guess because \(because), but your eyes decide."
    }

    // MARK: Contrast

    func contrast() -> DrapeRound {
        let skin = traits.skinL
        let towardLight = skin < config.contrastLightBelowSkin
        let direction: Double = towardLight ? 1 : -1
        let tint = config.neutralTint[traits.family]
        let range = config.contrastRoundLightness
        let steps: [(DrapeFamily, String, ContrastLevel, Double)] = [
            (.lowContrast, "low", .low, range.clamp(skin + direction * config.contrastLowStep)),
            (.medium, "medium", .medium, range.clamp(skin + direction * config.contrastMediumStep)),
            (.highContrast, "high", .high, towardLight ? config.contrastWhite : config.contrastBlack),
        ]
        let scale = steps.map(\.0)
        let predicted = traits.contrast.map { level in steps.first { $0.2 == level }?.0 ?? .medium }
        var swatcher = Swatcher()
        let options = steps.map { family, suffix, _, l in
            let color = swatcher.make("contrast.\(suffix)", LCh(l: l, c: tint.chroma, h: tint.hue), family)
            let fit = predicted.map { scaleFit(option: family, predicted: $0, scale: scale) } ?? .fine
            return DrapeOption(color: color, predictedFit: fit, why: contrastWhy(color, family: family, fit: fit, predicted: predicted))
        }
        return DrapeRound(
            id: "contrast",
            question: "Bold or blended?",
            teaches: predicted != nil
                ? "How much light-and-deep contrast your outfits can carry, from tonal to bold."
                : "Your photo couldn't measure your contrast, so your eyes decide how bold your pairings can be.",
            options: predicted != nil ? revealOrder(options) : options,
            dimension: .contrast
        )
    }

    private func contrastWhy(_ color: DrapeColor, family: DrapeFamily, fit: DrapeFit, predicted: DrapeFamily?) -> String {
        let name = Wording.capitalized(color.name)
        let kind = switch family {
        case .lowContrast: "a tonal"
        case .highContrast: "a bold"
        default: "a moderate"
        }
        guard let predicted else {
            return "\(name) makes \(kind) contrast with your skin: notice whether it frames your face or takes over."
        }
        let bolder = family == .highContrast || (family == .medium && predicted == .lowContrast)
        return switch fit {
        case .flattering: "\(name) makes \(kind) contrast with your skin, like your own colouring, so it should look striking and natural at once."
        case .fine: "\(name) makes \(bolder ? "more" : "less") contrast than your own colouring but should still work."
        case .unflattering:
            bolder
                ? "\(name) is a much bolder contrast than your own colouring, so it may take the attention from your face."
                : "\(name) sits close to your skin, softer than your own bold contrast, so it may look flat next to your features."
        }
    }

    // MARK: Metals

    /// The same metals at every depth and for every photo, so the photo and skin depth never decide which
    /// temperature votes a person can make; depth only tunes a metal's shade (`Metal.swatch`).
    func metals() -> DrapeRound {
        let options = Metal.allCases.map { metal in
            let fit = isStated ? Metal.fit(metal, family: traits.family) : .fine
            return DrapeOption(color: metal.swatch(traits), predictedFit: fit, why: metalWhy(metal, fit: fit))
        }
        return DrapeRound(
            id: "metals",
            question: "Gold or silver?",
            teaches: isStated
                ? "Which metal looks most natural against your skin, for jewellery, frames and finishes."
                : "Your photo couldn't show your undertone, so there's no favourite here: your eyes decide which metal looks most natural on you.",
            options: isStated ? revealOrder(options) : options,
            dimension: .metal
        )
    }

    private func metalWhy(_ metal: Metal, fit: DrapeFit) -> String {
        let name = Wording.capitalized(metal.swatch(traits).name)
        guard isStated else {
            return "\(name) \(metal.character): notice whether it melts into your skin or sits on top of it."
        }
        let trait = Wording.trait(traits.family)
        return switch fit {
        case .flattering: "\(name) \(metal.character) that echoes \(trait), so it should look like it belongs on you."
        case .fine: "\(name) \(metal.character), and it should sit comfortably with \(trait)."
        case .unflattering: "\(name) \(metal.character) that pulls against \(trait), so it may sit apart from your skin."
        }
    }

    // MARK: Face-off

    /// Two colours from each of the two closest seasons, the ones that set them furthest apart, alternating
    /// so neither season goes first twice. `favoured` (the photo's pick of the two, if any) is marked as the
    /// prediction.
    func faceOff(_ a: (Season, PaletteSections), _ b: (Season, PaletteSections), favoured: Season?) -> DrapeRound {
        func pool(_ s: PaletteSections) -> [DrapeColor] { s.accents + s.mainColors }
        func distinctive(_ mine: PaletteSections, from theirs: PaletteSections, avoiding taken: [DrapeColor]) -> [DrapeColor] {
            let others = pool(theirs)
            let ranked = pool(mine).sorted { x, y in
                let dx = others.map { deltaE2000(x.lab, $0.lab) }.min() ?? 0
                let dy = others.map { deltaE2000(y.lab, $0.lab) }.min() ?? 0
                return dx != dy ? dx > dy : x.id < y.id
            }
            var picked: [DrapeColor] = []
            for color in ranked where picked.count < 2 {
                let apart = (taken + picked).allSatisfy {
                    deltaE2000($0.lab, color.lab) >= config.minOptionDifference && $0.name != color.name
                }
                if apart { picked.append(color) }
            }
            return picked
        }
        let fromA = distinctive(a.1, from: b.1, avoiding: [])
        let fromB = distinctive(b.1, from: a.1, avoiding: fromA)
        func option(_ color: DrapeColor, _ season: Season, _ n: Int) -> DrapeOption {
            let definition = config.seasons.definition(season)
            let fit: DrapeFit = favoured == season ? .flattering : .fine
            let tagline = definition.tagline.prefix(1).lowercased() + definition.tagline.dropFirst()
            return DrapeOption(
                color: DrapeColor(id: "faceoff.\(season.rawValue).\(n)", name: color.name, lab: color.lab, hex: color.hex, family: color.family),
                predictedFit: fit,
                why: "\(Wording.capitalized(color.name)) is a \(season.name) colour: \(tagline)"
            )
        }
        var options: [DrapeOption] = []
        for i in 0..<max(fromA.count, fromB.count) {
            if i < fromA.count { options.append(option(fromA[i], a.0, i + 1)) }
            if i < fromB.count { options.append(option(fromB[i], b.0, i + 1)) }
        }
        return DrapeRound(
            id: "faceoff",
            question: "Which looks more like you?",
            teaches: "A final face-off between your two closest seasons, \(a.0.name) and \(b.0.name): your eyes settle it.",
            options: options,
            dimension: .faceOff
        )
    }
}

/// The metals the planner offers, one for each temperature the warm-or-cool round offers, voting as that
/// temperature does. Swatch hexes are typical renderings of each metal and finish, set by eye.
enum Metal: String, CaseIterable {
    case gold, silver, roseGold, bronze

    var id: String { "metal.\(rawValue)" }

    /// The temperature choosing this metal points to, −1 cool ... +1 warm.
    var temperature: Double {
        switch self {
        case .gold: 1
        case .silver: -1
        case .roseGold: 0
        case .bronze: 0.5
        }
    }

    var family: DrapeFamily {
        switch self {
        case .gold: .warm
        case .silver: .cool
        case .roseGold: .neutral
        case .bronze: .olive
        }
    }

    var character: String {
        switch self {
        case .gold: "has a warm, golden glow"
        case .silver: "has a cool, silvery sheen"
        case .roseGold: "blends warm gold with a soft pink"
        case .bronze: "has a deep, green-gold warmth"
        }
    }

    /// From the undertone family alone.
    static func fit(_ metal: Metal, family: UndertoneFamily) -> DrapeFit {
        switch (family, metal) {
        case (.cool, .silver), (.neutralCool, .silver), (.neutralCool, .roseGold),
             (.neutral, .gold), (.neutral, .silver), (.neutral, .roseGold),
             (.neutralWarm, .gold), (.neutralWarm, .roseGold),
             (.warm, .gold), (.olive, .gold), (.olive, .bronze):
            .flattering
        case (.cool, .gold), (.cool, .bronze), (.warm, .silver):
            .unflattering
        default:
            .fine
        }
    }

    /// The metal that suits a family best, with chroma (and, for a balanced undertone, depth) as modifiers.
    static func best(for traits: Traits) -> Metal {
        switch traits.family {
        case .cool, .neutralCool: .silver
        case .neutralWarm, .warm: .gold
        case .neutral: traits.isSoft ? .roseGold : traits.depthLevel >= .mediumDeep ? .gold : .silver
        case .olive: .gold
        }
    }

    /// Soft colouring and olive skin suit brushed and antique finishes; clear colouring suits high shine.
    func swatch(_ traits: Traits) -> DrapeColor {
        let brushed = traits.isSoft || traits.olive
        let (name, hex): (String, String) = switch self {
        case .gold:
            brushed ? (traits.depthLevel <= .light ? ("champagne gold", "#D9C08F") : ("antique gold", "#B39250")) : ("yellow gold", "#D4AF37")
        case .silver: brushed ? ("brushed silver", "#A9ACB0") : ("polished silver", "#C9CCD1")
        case .roseGold: ("rose gold", "#C99383")
        case .bronze: ("bronze", "#8C6A3A")
        }
        let lab = LabColor(hex: hex) ?? LabColor(l: 50, a: 0, b: 0)
        return DrapeColor(id: id, name: name, lab: lab, hex: hex, family: family)
    }
}
