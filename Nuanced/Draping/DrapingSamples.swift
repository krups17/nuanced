import FaceScan
import Foundation
import ToneProfile

/// Hand-written draping plans for previews, tests and screenshots, and the stand-in until the
/// Palette package's planner is linked (see `DrapingAdapter.swift`). A tiny adaptive planner: three
/// trait rounds (undertone, chroma, depth), then a face-off between the two closest seasons. The
/// guesses are generic for a "rich" (deeper, clearer) or "soft" (lighter, gentler) colouring, not
/// computed for the person, and every season reuses one of two hand-written palettes.
nonisolated enum DrapingSamples {
    enum Kind: String, CaseIterable, Sendable {
        case rich, soft
    }

    /// Rich for medium skin and deeper, soft for lighter skin.
    static func kind(for profile: PersonalColorProfile?, confirmedDepth: DepthLevel?) -> Kind {
        guard let depth = confirmedDepth ?? profile?.depth.level else { return .rich }
        return depth >= .medium ? .rich : .soft
    }

    static func script(_ kind: Kind) -> DrapingScript {
        let planner = Planner(kind: kind)
        return DrapingScript(
            opener: planner.opener,
            nextRound: { planner.nextRound($0) },
            metals: planner.metals,
            predicted: planner.predicted,
            verdict: { planner.verdict($0) },
            palette: { planner.palette($0) }
        )
    }

    static func swatch(_ id: String, _ name: String, _ hex: String, _ family: String) -> DrapeSwatch {
        DrapeSwatch(id: id, name: name, hex: hex, lab: LabColor(hex: hex) ?? LabColor(l: 50, a: 0, b: 0), family: family)
    }

    private static func cloth(_ swatch: DrapeSwatch, _ guess: DrapeGuess, _ why: String) -> DrapeCloth {
        DrapeCloth(swatch: swatch, guess: guess, why: why)
    }

    static let gold = swatch("metal.gold", "gold", "#D4AF37", "warm")
    static let silver = swatch("metal.silver", "silver", "#C4C7CC", "cool")
    static let roseGold = swatch("metal.roseGold", "rose gold", "#B76E79", "neutral")
    static let copper = swatch("metal.copper", "copper", "#B87333", "warm")

    /// Each season's lean: temperature (cool −1 to warm 1), chroma (soft −1 to bright 1) and depth
    /// (light −1 to deep 1); a signature drape for the face-off; and a line about them.
    static let seasons: [DrapingSeason: (lean: SIMD3<Double>, drape: DrapeSwatch, tagline: String)] = [
        .lightSpring: ([0.5, 0.3, -1], swatch("season.lightSpring", "peach blossom", "#F6B39A", "warm"), "Light, warm and fresh, like a spring morning."),
        .warmSpring: ([1, 0.4, 0], swatch("season.warmSpring", "marigold", "#F0A030", "warm"), "Warm and sunny, with a golden glow."),
        .brightSpring: ([0.4, 1, 0], swatch("season.brightSpring", "coral", "#FF6F59", "warm"), "Clear, warm and vivid: colour loves you."),
        .lightSummer: ([-0.5, -0.2, -1], swatch("season.lightSummer", "powder pink", "#E8B4C8", "cool"), "Light, cool and airy, like a summer sky."),
        .coolSummer: ([-1, -0.3, 0], swatch("season.coolSummer", "soft raspberry", "#B84F7A", "cool"), "Cool and gentle, with a rosy calm."),
        .softSummer: ([-0.4, -1, 0], swatch("season.softSummer", "dusty rose", "#C98D98", "cool"), "Soft, cool and calm: you glow in gentle, rosy colour."),
        .softAutumn: ([0.4, -1, 0.2], swatch("season.softAutumn", "sage", "#9CAF88", "warm"), "Soft and warm, like late afternoon light."),
        .warmAutumn: ([1, -0.4, 0.3], swatch("season.warmAutumn", "terracotta", "#C0623B", "warm"), "Warm and rich, like autumn leaves in the sun."),
        .deepAutumn: ([0.5, -0.2, 1], swatch("season.deepAutumn", "mahogany", "#7B3B2A", "warm"), "Deep, warm and rich, like spice and polished wood."),
        .deepWinter: ([-0.4, 0.4, 1], swatch("season.deepWinter", "emerald", "#00875A", "cool"), "Deep, clear and striking: you shine in rich, vivid colour."),
        .coolWinter: ([-1, 0.5, 0.4], swatch("season.coolWinter", "fuchsia", "#C8217D", "cool"), "Cool, crisp and striking, like fresh snow and evergreen."),
        .brightWinter: ([-0.4, 1, 0.2], swatch("season.brightWinter", "cobalt blue", "#1F4FB8", "cool"), "Clear, cool and vivid, like jewels in winter light."),
    ]

    private struct Planner: Sendable {
        let kind: Kind
        let opener: DrapeStep
        let rounds: [DrapeStep]
        let metals: DrapeStep
        let predicted: SeasonResult
        let base: DrapedPalette

        init(kind: Kind) {
            self.kind = kind
            switch kind {
            case .rich:
                predicted = SeasonResult(season: .deepWinter, runnerUp: .brightWinter, confidence: 0.6, reasons: ["Your colouring reads deep and clear in the photo."], basis: .photoEstimate)
                opener = DrapeStep(
                    id: "opener", question: "Watch your face as the cloths change.",
                    teaches: "Colour next to your face changes how your skin, eyes and smile read.",
                    cloths: [
                        cloth(swatch("dustyPeach", "dusty peach", "#E3B9A0", "warm"), .unflattering, "This soft peach is lovely, but see how it sits so close to your skin that the two blur together?"),
                        cloth(swatch("emerald", "emerald", "#00875A", "cool"), .flattering, "Emerald holds its own next to you, and your eyes come forward."),
                        cloth(swatch("cobalt", "cobalt blue", "#1F4FB8", "cool"), .flattering, "Cobalt is clear and deep, like your colouring."),
                        cloth(swatch("ruby", "ruby red", "#B3122E", "neutral"), .flattering, "A clear ruby: see how your smile picks it up?"),
                    ],
                    dimension: .overall
                )
                rounds = [
                    Self.round("undertone", .undertone, "Two reds: one with orange in it, one with blue.", [
                        cloth(swatch("tomato", "tomato red", "#D3382B", "warm"), .fine, "A warm red, with orange in it."),
                        cloth(swatch("berryRed", "berry red", "#A6124A", "cool"), .flattering, "A cool red, with blue in it."),
                    ]),
                    Self.round("chroma", .chroma, "The same teal, once softened with grey and once clear.", [
                        cloth(swatch("dustyTeal", "dusty teal", "#6F9491", "soft"), .unflattering, "A soft, greyed teal."),
                        cloth(swatch("brightTeal", "bright teal", "#00808A", "bright"), .flattering, "A clear, saturated teal."),
                    ]),
                    Self.round("depth", .depth, "A pale colour against a deep one.", [
                        cloth(swatch("paleBlush", "pale blush", "#F2D3D0", "light"), .unflattering, "A pale, airy pink."),
                        cloth(swatch("aubergine", "aubergine", "#4B1E3A", "deep"), .flattering, "A deep, rich aubergine."),
                    ]),
                ]
                metals = Self.metalStep([(gold, .fine), (silver, .flattering), (roseGold, .fine), (copper, .fine)])
                base = DrapedPalette(
                    season: .deepWinter, tagline: "", headline: "Rich, vivid colour is yours.",
                    neutrals: [swatch("inkBlack", "ink black", "#1C1B1F", "neutral"), swatch("crispWhite", "crisp white", "#F7F5F0", "neutral"), swatch("chocolate", "chocolate", "#4A2C22", "neutral"), swatch("charcoal", "charcoal", "#36383C", "neutral")],
                    mainColors: [swatch("emerald", "emerald", "#00875A", "cool"), swatch("cobalt", "cobalt blue", "#1F4FB8", "cool"), swatch("ruby", "ruby red", "#B3122E", "neutral"), swatch("aubergine", "aubergine", "#4B1E3A", "deep"), swatch("brightTeal", "bright teal", "#00808A", "bright"), swatch("berryRed", "berry red", "#A6124A", "cool")],
                    accents: [swatch("fuchsia", "fuchsia", "#C8217D", "cool"), swatch("lemon", "lemon", "#F4E04D", "cool"), swatch("icyBlue", "icy blue", "#CFE3F2", "cool")],
                    avoid: [swatch("dustyPeach", "dusty peach", "#E3B9A0", "warm"), swatch("mushroom", "mushroom taupe", "#A8998A", "soft"), swatch("camel", "camel", "#C19A6B", "warm")],
                    bestMetal: silver, metalNote: "Bright silver and platinum keep up with your contrast.",
                    lipFamilies: [swatch("lip.berry", "berry", "#8E1C46", "cool"), swatch("lip.trueRed", "true red", "#B01B2E", "neutral"), swatch("lip.deepPlum", "deep plum", "#5B1F3F", "deep")],
                    blushFamilies: [swatch("blush.raspberry", "raspberry", "#B8325A", "cool"), swatch("blush.deepRose", "deep rose", "#9C3A55", "cool")]
                )
            case .soft:
                predicted = SeasonResult(season: .softSummer, runnerUp: .lightSummer, confidence: 0.55, reasons: ["Your colouring reads cool and gentle in the photo."], basis: .photoEstimate)
                opener = DrapeStep(
                    id: "opener", question: "Watch your face as the cloths change.",
                    teaches: "Colour next to your face changes how your skin, eyes and smile read.",
                    cloths: [
                        cloth(swatch("pumpkin", "pumpkin orange", "#E3731B", "warm"), .unflattering, "This pumpkin is a bold, warm colour. See how it fights your cool tones and takes over?"),
                        cloth(swatch("dustyRose", "dusty rose", "#C98D98", "cool"), .flattering, "Dusty rose echoes the soft pink in your skin."),
                        cloth(swatch("softNavy", "soft navy", "#3A4A6B", "cool"), .flattering, "A soft navy frames you without shouting."),
                        cloth(swatch("lavenderGrey", "lavender grey", "#A59DB8", "cool"), .flattering, "Lavender grey: gentle, cool and calm, like your colouring."),
                    ],
                    dimension: .overall
                )
                rounds = [
                    Self.round("undertone", .undertone, "Two pinks: one with yellow in it, one with blue.", [
                        cloth(swatch("peach", "peach", "#F2A983", "warm"), .unflattering, "A warm peach, with yellow in it."),
                        cloth(swatch("rosePink", "rose pink", "#E39AAE", "cool"), .flattering, "A cool rose pink, with blue in it."),
                    ]),
                    Self.round("chroma", .chroma, "The same blue, once vivid and once softened with grey.", [
                        cloth(swatch("electricBlue", "electric blue", "#1E5BFF", "bright"), .unflattering, "A vivid, saturated blue."),
                        cloth(swatch("dustyBlue", "dusty blue", "#7D97B5", "soft"), .flattering, "A soft, greyed blue."),
                    ]),
                    Self.round("depth", .depth, "A light colour against a deep one.", [
                        cloth(swatch("softMauve", "soft mauve", "#B9A0B4", "light"), .flattering, "A light, soft mauve."),
                        cloth(swatch("blackCherry", "black cherry", "#4A1C2C", "deep"), .fine, "A deep black cherry."),
                    ]),
                ]
                metals = Self.metalStep([(silver, .flattering), (gold, .fine), (roseGold, .flattering)])
                base = DrapedPalette(
                    season: .softSummer, tagline: "", headline: "Gentle, rosy colour is yours.",
                    neutrals: [swatch("softCharcoal", "soft charcoal", "#4C4F57", "neutral"), swatch("doveGrey", "dove grey", "#B9B6B3", "neutral"), swatch("softWhite", "soft white", "#F4F1EC", "neutral"), swatch("greyedNavy", "greyed navy", "#3E4A61", "neutral")],
                    mainColors: [swatch("dustyRose", "dusty rose", "#C98D98", "cool"), swatch("softNavy", "soft navy", "#3A4A6B", "cool"), swatch("dustyBlue", "dusty blue", "#7D97B5", "soft"), swatch("softMauve", "soft mauve", "#B9A0B4", "light"), swatch("sage", "sage", "#9CAF9C", "soft"), swatch("rosePink", "rose pink", "#E39AAE", "cool")],
                    accents: [swatch("raspberry", "raspberry", "#B03A5B", "cool"), swatch("softTeal", "soft teal", "#4F8F8D", "soft"), swatch("lavender", "lavender", "#A497C9", "cool")],
                    avoid: [swatch("pumpkin", "pumpkin orange", "#E3731B", "warm"), swatch("jetBlack", "jet black", "#111111", "deep"), swatch("mustard", "mustard", "#C9A227", "warm")],
                    bestMetal: silver, metalNote: "Soft, brushed silver sits coolly and calmly against your skin.",
                    lipFamilies: [swatch("lip.rose", "rose", "#B76E7E", "cool"), swatch("lip.softBerry", "soft berry", "#94485E", "cool"), swatch("lip.mauvePink", "mauve pink", "#B07A8C", "cool")],
                    blushFamilies: [swatch("blush.coolPink", "cool pink", "#E08FA3", "cool"), swatch("blush.softRose", "soft rose", "#D49AA0", "cool")]
                )
            }
        }

        private static func round(_ id: String, _ dimension: DrapingDimension, _ teaches: String, _ cloths: [DrapeCloth]) -> DrapeStep {
            DrapeStep(id: id, question: DrapingCopy.roundQuestion, teaches: teaches, cloths: cloths, dimension: dimension)
        }

        private static func metalStep(_ metals: [(DrapeSwatch, DrapeGuess)]) -> DrapeStep {
            let why = ["metal.gold": "Warm, glowing gold.", "metal.silver": "Cool, bright silver.", "metal.roseGold": "Soft, pinkish rose gold.", "metal.copper": "Deep, warm copper."]
            return DrapeStep(
                id: "metals", question: DrapingCopy.metalQuestion, teaches: "Metal next to your face, the way jewellery sits.",
                cloths: metals.map { cloth($0.0, $0.1, why[$0.0.id] ?? "") }, dimension: .metal
            )
        }

        /// The planner's own id for its face-off round.
        static let faceOffID = "faceoff"

        /// The trait rounds in order, then the face-off between the two closest seasons.
        func nextRound(_ choices: [DrapingChoice]) -> DrapeStep? {
            let answered = Set(choices.map(\.roundID))
            if let round = rounds.first(where: { !answered.contains($0.id) }) { return round }
            guard !answered.contains(Self.faceOffID) else { return nil }
            let ranked = ranking(choices)
            return faceOff(ranked[0], ranked[1])
        }

        private func faceOff(_ first: DrapingSeason, _ second: DrapingSeason) -> DrapeStep {
            let pair = [first, second].sorted { $0.rawValue < $1.rawValue }
            return DrapeStep(
                id: Self.faceOffID, question: DrapingCopy.roundQuestion, teaches: "Your two closest seasons, side by side.",
                cloths: pair.compactMap { season in
                    seasons[season].map { cloth($0.drape, season == predicted.season ? .flattering : .fine, "A \(season.name) colour.") }
                },
                dimension: .faceOff
            )
        }

        /// Their lean from their picks, filling gaps from the photo's guess.
        private func lean(_ choices: [DrapingChoice]) -> (lean: SIMD3<Double>, answered: Int) {
            var lean = seasons[predicted.season]?.lean ?? .zero
            var answered = 0
            for choice in choices {
                guard let cloth = rounds.first(where: { $0.id == choice.roundID })?.cloths.first(where: { $0.id == choice.chosenColorID }) else { continue }
                answered += 1
                switch cloth.swatch.family {
                case "warm": lean.x = 1
                case "cool": lean.x = -1
                case "bright": lean.y = 1
                case "soft": lean.y = -1
                case "deep": lean.z = 1
                case "light": lean.z = -1
                default: break
                }
            }
            return (lean, answered)
        }

        private func ranking(_ choices: [DrapingChoice]) -> [DrapingSeason] {
            let lean = lean(choices).lean
            func distance(_ season: DrapingSeason) -> Double {
                let d = (seasons[season]?.lean ?? .zero) - lean
                return (d * d).sum()
            }
            return DrapingSeason.allCases.sorted { distance($0) < distance($1) }
        }

        func verdict(_ choices: [DrapingChoice]) -> SeasonResult {
            let (_, answered) = lean(choices)
            let ranked = ranking(choices)
            let faceOff = choices.first { $0.roundID == Self.faceOffID }
            let picked = faceOff.flatMap { choice in DrapingSeason.allCases.first { seasons[$0]?.drape.id == choice.chosenColorID } }
            let season = picked ?? ranked[0]
            let runnerUp = ranked.prefix(2).first { $0 != season }
            let basis: SeasonResult.Basis = picked != nil || answered == rounds.count ? .yourChoices : answered == 0 ? .photoEstimate : .both
            let reasons = choices.compactMap { choice in
                rounds.first { $0.id == choice.roundID }?.cloths.first { $0.id == choice.chosenColorID }.map { "You picked the \($0.swatch.name)." }
            }
            return SeasonResult(season: season, runnerUp: runnerUp, confidence: basis == .photoEstimate ? predicted.confidence : 0.8, reasons: reasons, basis: basis)
        }

        /// The decided season's line on the hand-written palette, with their metal pick leading.
        func palette(_ choices: [DrapingChoice]) -> DrapedPalette {
            let season = verdict(choices).season
            let metal = choices.first { $0.roundID == metals.id }.flatMap { choice in
                metals.cloths.first { $0.id == choice.chosenColorID }?.swatch
            }
            return DrapedPalette(
                season: season, tagline: seasons[season]?.tagline ?? "", headline: base.headline, neutrals: base.neutrals,
                mainColors: base.mainColors, accents: base.accents, avoid: base.avoid, bestMetal: base.bestMetal,
                metalNote: base.metalNote, lipFamilies: base.lipFamilies, blushFamilies: base.blushFamilies
            )
            .leading(metal: metal)
        }
    }
}
