import ToneProfile
#if canImport(Palette)
import Palette
#endif

// The one place that knows the Palette package. The package is linked to the app target, so its
// planner drives the draping; the hand-written samples only stand in if it's ever unlinked.

extension DrapingScript {
    /// The draping plan for this person.
    nonisolated static func forPerson(_ profile: PersonalColorProfile, confirmedDepth: DepthLevel?) -> DrapingScript {
        #if canImport(Palette)
        DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: confirmedDepth)
        #else
        DrapingSamples.script(DrapingSamples.kind(for: profile, confirmedDepth: confirmedDepth))
        #endif
    }
}

#if canImport(Palette)
nonisolated enum DrapingAdapter {
    /// The opener comes from the planner's fixed plan and decides nothing; `nextRound` starts after it.
    static func script(planner: DrapingPlanner, profile: PersonalColorProfile, confirmedDepth: DepthLevel?) -> DrapingScript {
        let plan = planner.plan(for: profile, confirmedDepth: confirmedDepth)
        return DrapingScript(
            opener: step(plan.opener),
            nextRound: { choices in
                planner.nextRound(for: profile, confirmedDepth: confirmedDepth, choices: choices.map(choice)).map(step)
            },
            metals: step(plan.metals),
            predicted: planner.predictedSeason(for: profile, confirmedDepth: confirmedDepth).map(verdict),
            verdict: { choices in
                planner.verdict(for: profile, confirmedDepth: confirmedDepth, choices: choices.map(choice)).map(verdict)
            },
            palette: { choices in
                planner.palette(for: profile, confirmedDepth: confirmedDepth, choices: choices.map(choice)).map(palette)
            }
        )
    }

    static func swatch(_ color: DrapeColor) -> DrapeSwatch {
        DrapeSwatch(id: color.id, name: color.name, hex: color.hex, lab: color.lab, family: color.family.rawValue)
    }

    static func guess(_ fit: DrapeFit) -> DrapeGuess {
        switch fit {
        case .flattering: .flattering
        case .fine: .fine
        case .unflattering: .unflattering
        }
    }

    static func dimension(_ dimension: DrapeDimension) -> DrapingDimension {
        switch dimension {
        case .overall: .overall
        case .undertone: .undertone
        case .chroma: .chroma
        case .depth: .depth
        case .contrast: .contrast
        case .metal: .metal
        case .faceOff: .faceOff
        }
    }

    static func step(_ round: DrapeRound) -> DrapeStep {
        DrapeStep(
            id: round.id, question: round.question, teaches: round.teaches,
            cloths: round.options.map { DrapeCloth(swatch: swatch($0.color), guess: guess($0.predictedFit), why: $0.why) },
            dimension: dimension(round.dimension)
        )
    }

    static func season(_ season: Season) -> DrapingSeason {
        switch season {
        case .lightSpring: .lightSpring
        case .warmSpring: .warmSpring
        case .brightSpring: .brightSpring
        case .lightSummer: .lightSummer
        case .coolSummer: .coolSummer
        case .softSummer: .softSummer
        case .softAutumn: .softAutumn
        case .warmAutumn: .warmAutumn
        case .deepAutumn: .deepAutumn
        case .deepWinter: .deepWinter
        case .coolWinter: .coolWinter
        case .brightWinter: .brightWinter
        }
    }

    static func verdict(_ verdict: SeasonVerdict) -> SeasonResult {
        let basis: SeasonResult.Basis = switch verdict.basis {
        case .yourChoices: .yourChoices
        case .photoEstimate: .photoEstimate
        case .both: .both
        }
        return SeasonResult(
            season: season(verdict.season), runnerUp: verdict.runnerUp.map { season($0) },
            confidence: verdict.confidence, reasons: verdict.reasons, basis: basis
        )
    }

    static func palette(_ palette: PersonalPalette) -> DrapedPalette {
        DrapedPalette(
            season: season(palette.season),
            tagline: palette.tagline,
            headline: palette.headline,
            neutrals: palette.neutrals.map(swatch),
            mainColors: palette.mainColors.map(swatch),
            accents: palette.accents.map(swatch),
            avoid: palette.avoid.map(swatch),
            bestMetal: swatch(palette.bestMetal),
            metalNote: palette.metalNote,
            lipFamilies: palette.lipFamilies.map(swatch),
            blushFamilies: palette.blushFamilies.map(swatch)
        )
    }

    static func choice(_ choice: DrapingChoice) -> DrapeChoice {
        choice.isSkipped ? .skipped(roundID: choice.roundID) : DrapeChoice(roundID: choice.roundID, chosenColorID: choice.chosenColorID)
    }
}
#endif
