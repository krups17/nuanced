import Foundation

/// The draping's own words. Lines about a drape are about the colour, never the person; the app's
/// guess only ever comes after their choice, and their choice is what's saved.
nonisolated enum DrapingCopy {
    static let openerEyebrow = "First look"
    static let openerIntro = "Let's start with this one. Don't look at the colour, look at your face."
    /// When the plan gives no line for the clashing drape.
    static let clashFallback = "A lovely colour, just not yours. See how it pulls the eye away from your face?"
    /// Said as each drape that suits them lands, before the drape's own line.
    static let delights = ["There you are.", "Oh, look at that.", "And again. See it?", "Lovely."]
    static let handOver = "Your turn. Flick the cloth away or tap it to flip, and put one back to compare."
    static let voiceOverHandOver = "Flip to the next cloth when you're ready."

    static let roundQuestion = "Which one makes you glow?"
    static let metalQuestion = "Are you a gold girl or a silver girl?"

    static func feedback(_ feedback: GuessFeedback) -> String {
        switch feedback {
        case .agreed: "We thought so too."
        case .leaned, .differed: "Interesting, you saw something the photo didn't."
        case .open: "The photo couldn't call this one, so it's all your eyes."
        }
    }

    static let choiceWins = "Your choice is the one we'll save."

    static func metalReveal(_ name: String) -> String {
        "\(capitalised(name)) girl it is!"
    }

    static func delight(_ index: Int) -> String {
        delights[index % delights.count]
    }

    /// Progress without promising a count: rounds adapt to their picks.
    static func eyebrow(_ stage: DrapingSequence.Stage, dimension: DrapingDimension?) -> String {
        switch stage {
        case .opener: openerEyebrow
        case .round(let answered):
            if dimension == .faceOff { "Down to the last two" }
            else if answered == 0 { "Let's begin" + (dimension.map { " · \(title($0))" } ?? "") }
            else { "Getting closer" + (dimension.map { " · \(title($0))" } ?? "") }
        case .metals: "Gold or silver"
        case .reveal: "Your season"
        }
    }

    static func title(_ dimension: DrapingDimension) -> String {
        switch dimension {
        case .overall: openerEyebrow
        case .undertone: "Warm or cool"
        case .chroma: "Soft or bright"
        case .depth: "Light or deep"
        case .contrast: "Gentle or striking"
        case .metal: "Gold or silver"
        case .faceOff: "Your two closest seasons"
        }
    }

    /// What VoiceOver says for a drape: its name and hex, spelled out.
    static func spoken(_ swatch: DrapeSwatch) -> String {
        "\(capitalised(swatch.name)), hex \(ColourName.spokenHex(swatch.hex))"
    }

    // MARK: - The reveal

    static let revealBeat = "And your season is…"
    static let revealEyebrow = "Your season"

    /// The hero line. The photo's estimate is never stated as fact.
    static func seasonHeadline(_ season: DrapingSeason, basis: SeasonResult.Basis) -> String {
        basis == .photoEstimate ? "Your photo suggests \(season.name)" : "You're a \(season.name)"
    }

    static func runnerUp(_ season: DrapingSeason) -> String {
        "with a little \(season.name) in you"
    }

    /// What VoiceOver hears as the season appears: the same words as the screen.
    static func revealAnnouncement(_ verdict: SeasonResult, tagline: String) -> String {
        let runnerUp = verdict.runnerUp.map { ", \(runnerUp($0))" } ?? ""
        return "\(seasonHeadline(verdict.season, basis: verdict.basis))\(runnerUp). \(tagline)"
    }

    /// The share card's words above the season name.
    static func cardLead(_ basis: SeasonResult.Basis) -> String {
        basis == .photoEstimate ? "My photo suggests" : "I'm a"
    }

    /// What the season rests on, only after their picks: theirs always wins, and the photo's guess is
    /// only named when it made one.
    /// - Parameter compared: The axes their own picks set.
    static func photoGuess(predicted: DrapingSeason?, verdict: SeasonResult, compared: Set<SeasonAxis>) -> String {
        switch verdict.basis {
        case .photoEstimate:
            return "You skipped the rounds, so this is the photo's estimate. Drape again any time to let your eyes decide."
        case .both:
            let chosen = SeasonAxis.allCases.filter { compared.contains($0) }.map(axisName)
            let filled = SeasonAxis.allCases.filter { !compared.contains($0) }.map(axisName)
            guard !chosen.isEmpty, !filled.isEmpty else {
                return "Some of this came from your picks and some from the photo. Drape again any time to decide the rest yourself."
            }
            return "Your own eyes chose \(list(chosen)). The photo filled in \(list(filled)). Drape again any time to choose those yourself."
        case .yourChoices:
            guard let predicted else { return "The photo couldn't make a guess, so this one is all your own eyes." }
            if predicted == verdict.season { return "The photo guessed \(predicted.name) too." }
            return "The photo guessed \(predicted.name); your eyes said \(verdict.season.name), and your eyes win."
        }
    }

    static func axisName(_ axis: SeasonAxis) -> String {
        switch axis {
        case .warmCool: "warm or cool"
        case .lightDeep: "light or deep"
        case .softBright: "soft or bright"
        }
    }

    /// "warm or cool, and soft or bright": the comma keeps each "or" pair together.
    private static func list(_ items: [String]) -> String {
        items.joined(separator: ", and ")
    }

    /// When there's no season to name: nothing picked and nothing the photo can say, or picks that sit
    /// exactly between two seasons.
    static let noSeasonTitle = "Let's let your eyes decide"
    static let noSeasonBody = "Your season isn't settled yet, and we'd rather not guess. Drape again and pick the cloths that make you glow. Nothing has been saved as your season."
    static let drapeAgain = "Drape again"
    static let carryOnWithoutSeason = "Carry on for now"

    static let neutralsTitle = "Your neutrals"
    static let mainTitle = "Your colours"
    static let accentsTitle = "Accents"
    static let metalTitle = "Your metal"
    static let lipsTitle = "Lips"
    static let blushTitle = "Blush"
    static let skipTitle = "Ones to skip"
    static let skipNote = "Lovely colours, just not doing the most for you."
    static let shareTitle = "My Nuanced palette"

    static func capitalised(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Words the draping never uses: they frame skin as a problem to fix, carry a colourism history,
    /// or are US spelling.
    static let avoidedWords = ["brighten", "fair", "dull", "ashy", "sallow", "washed out", "washes you out", "flaw", "color"]
}
