import FaceScan
import Foundation
import ToneProfile

/// Plans a draping session, decides the person's season from their own choices, and builds their palette.
/// Pure and deterministic: the same profile, depth and choices always give the same result.
///
/// **What this is.** Colour-analysis convention (twelve seasons, each warm or cool, light or deep, soft or
/// bright) and first-principles colour harmony in CIELAB, with provisional values throughout
/// (`PaletteConfiguration`, `SeasonData`). Nothing here has been validated against people's own
/// judgements, and the photo's profile is itself an unvalidated estimate. So the photo only orders drapes
/// and breaks ties; the person's choices decide.
///
/// **Deep skin first.** Light or deep is never read from skin depth: the light-or-deep drapes are set
/// relative to the person's own depth and the photo's lean on that axis comes from contrast alone, so a
/// deep-skinned person can land in any of the twelve seasons. No palette assumes pale skin: crisp white
/// and near-black are offered whenever the palette carries contrast, pale colours are kept crisp when they
/// appear on deep skin, and every palette has jewel and earth tones.
///
/// **A session.** Show `plan(for:confirmedDepth:).opener` first (one colour that clearly fights, then
/// ones that suit; it decides nothing). Then call `nextRound(for:confirmedDepth:choices:)` with the choices
/// so far until it returns `nil`: the metals, warm or cool, light or deep, soft or bright, then a face-off
/// between the two closest seasons when they're close. A round the person skips goes in as
/// `DrapeChoice.skipped(roundID:)`. Then `verdict(...)` names the season (or `nil` when there's no honest
/// result) and `palette(for:profile:confirmedDepth:)` gives its palette. The rest of `plan` is a fixed
/// sequence of the same kind of rounds, for previews.
public struct DrapingPlanner: Sendable {
    public var configuration: PaletteConfiguration

    public init(configuration: PaletteConfiguration = .init()) {
        self.configuration = configuration
    }

    /// - Parameter confirmedDepth: the depth step the person confirmed, or `nil` to use the photo's.
    public func plan(for profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil) -> DrapingPlan {
        let photo = Traits(profile: profile, confirmedDepth: confirmedDepth, configuration: configuration)
        let builder = RoundBuilder(config: configuration, traits: photo)
        let none = SessionChoices([])
        let predicted = SeasonEngine(config: configuration, photo: photo).verdict(none)
        return DrapingPlan(
            opener: builder.opener(),
            rounds: [builder.undertone(), builder.chroma(), builder.depth(), builder.contrast()],
            metals: builder.metals(),
            palette: predicted.map { seasonPalette($0.season, photo: photo, choices: none, context: .photo) }
        )
    }

    /// The photo's estimate before any choices, or `nil` when the photo gives no estimate: it couldn't
    /// read an undertone, or its reading sits exactly between seasons. Show it only after the person has
    /// chosen, so it can't steer what they see.
    public func predictedSeason(for profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil) -> SeasonVerdict? {
        verdict(for: profile, confirmedDepth: confirmedDepth, choices: [])
    }

    /// The next round to show after the opener, given the choices so far, or `nil` once the season is
    /// decided. The order is the metals, warm or cool, light or deep, soft or bright, then a face-off
    /// between the two closest seasons unless one is already clearly ahead. A round comes back until it has
    /// a choice or a skip (`DrapeChoice.skipped(roundID:)`). There's no face-off unless the person's own
    /// picks set warm or cool (in the metals or the warm-or-cool round), light or deep, and soft or bright.
    /// Light-or-deep and soft-or-bright drapes are shown in the temperature the person has chosen.
    public func nextRound(
        for profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil, choices: [DrapeChoice]
    ) -> DrapeRound? {
        let photo = Traits(profile: profile, confirmedDepth: confirmedDepth, configuration: configuration)
        let session = SessionChoices(choices)
        let engine = SeasonEngine(config: configuration, photo: photo)
        var drape = photo
        if let t = session.temperature(configuration.seasons.decision) {
            drape.temperature = t
            drape.olive = session.olive(photo: photo)
        }
        let builder = RoundBuilder(config: configuration, traits: photo, drapeTraits: drape)
        if let id = SeasonEngine.sequence.first(where: { session.answered[$0] == nil }) {
            return builder.round(id)
        }
        guard !session.skipped("faceoff"), engine.faceOffPick(session) == nil, let pair = engine.faceOffPair(session) else {
            return nil
        }
        let (a, b) = pair
        // The photo's pick of the two, unless it can't tell them apart.
        let photoOrder = engine.ranked(SessionChoices([])).filter { $0.season == a || $0.season == b }
        let favoured: Season? = photo.temperature == nil || photoOrder.count < 2 || engine.tied(photoOrder[0], photoOrder[1])
            ? nil : photoOrder[0].season
        return builder.faceOff(
            (a, seasonSections(a, photo: photo, choices: session).sections),
            (b, seasonSections(b, photo: photo, choices: session).sections),
            favoured: favoured
        )
    }

    /// The season the choices point to. With no choices (or only skips) it's the photo's estimate (`basis`
    /// `.photoEstimate`, capped confidence); each choice outranks the photo on its axis, and a pick in the
    /// face-off `nextRound` offers for these choices decides outright. Choices with unknown round or colour
    /// ids are ignored.
    ///
    /// `nil` means there's no result to show: nothing was chosen and the photo gives no estimate, or the
    /// choices and the photo sit exactly between two seasons and no face-off settled it.
    public func verdict(
        for profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil, choices: [DrapeChoice]
    ) -> SeasonVerdict? {
        let photo = Traits(profile: profile, confirmedDepth: confirmedDepth, configuration: configuration)
        return SeasonEngine(config: configuration, photo: photo).verdict(SessionChoices(choices))
    }

    /// A season's palette, personalised for the person's depth (and olive undertone, in warm seasons).
    public func palette(
        for season: Season, profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil
    ) -> PersonalPalette {
        let photo = Traits(profile: profile, confirmedDepth: confirmedDepth, configuration: configuration)
        return seasonPalette(season, photo: photo, choices: SessionChoices([]), context: .direct)
    }

    /// The palette of the season the choices decide, with the person's chosen metal (exactly the swatch the
    /// metals round showed), contrast and olive lean applied. `nil` when `verdict` is.
    public func palette(
        for profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil, choices: [DrapeChoice]
    ) -> PersonalPalette? {
        let photo = Traits(profile: profile, confirmedDepth: confirmedDepth, configuration: configuration)
        let session = SessionChoices(choices)
        guard let verdict = SeasonEngine(config: configuration, photo: photo).verdict(session) else { return nil }
        return seasonPalette(
            verdict.season, photo: photo, choices: session,
            context: verdict.basis == .photoEstimate ? .photo : .choices(verdict.basis)
        )
    }

    /// Which of the plan's predictions the person's own eyes confirmed or contradicted, and what that
    /// implies. Choices for rounds or colours not in `plan` (including the adaptive face-off) are listed in
    /// `ignoredChoices`.
    public func agreement(of choices: [DrapeChoice], with plan: DrapingPlan) -> DrapeAgreement {
        Agreement(decision: configuration.seasons.decision).agreement(of: choices, with: plan)
    }

    // MARK: Palettes

    enum HeadlineContext: Equatable {
        case direct
        case photo
        case choices(SeasonBasis)
    }

    func seasonSections(_ season: Season, photo: Traits, choices: SessionChoices) -> (traits: Traits, sections: PaletteSections) {
        let definition = configuration.seasons.definition(season)
        let decision = configuration.seasons.decision
        let traits = Traits(
            season: definition, person: photo, olive: choices.olive(photo: photo), contrast: choices.contrast, decision: decision
        )
        let sections = definition.colours.map { explicit($0, traits: traits, photo: photo) }
            ?? PaletteBuilder(config: configuration, traits: traits).sections()
        return (traits, sections)
    }

    /// Colours given in the season data, each moved in L* toward the person's depth.
    private func explicit(_ colours: SeasonColours, traits: Traits, photo: Traits) -> PaletteSections {
        let shift = (photo.colourDepth - colours.referenceDepth) * configuration.seasons.decision.depthPersonalisation
        var swatcher = Swatcher()
        let family = traits.temperatureFamily
        let opposite: DrapeFamily = family == .cool ? .warm : family == .neutral ? .neutral : .cool
        func list(_ section: String, _ swatches: [NamedSwatch], _ family: DrapeFamily) -> [DrapeColor] {
            swatches.enumerated().compactMap { i, swatch in
                guard let lab = swatch.lab else { return nil }
                var lch = LCh(lab)
                lch.l = min(max(lch.l + shift, 5), 97)
                let mapped = Gamut.mapped(lch)
                return swatcher.given("\(section).\(i)", name: swatch.name, lab: LabColor(hex: mapped.lab.hex) ?? mapped.lab, family: family)
            }
        }
        return PaletteSections(
            neutrals: list("neutral", colours.neutrals, family),
            mainColors: list("main", colours.mainColors, family),
            accents: list("accent", colours.accents, family),
            avoid: list("avoid", colours.avoid, opposite),
            lipFamilies: list("lip", colours.lipFamilies, family),
            blushFamilies: list("blush", colours.blushFamilies, family)
        )
    }

    func seasonPalette(_ season: Season, photo: Traits, choices: SessionChoices, context: HeadlineContext) -> PersonalPalette {
        let (traits, sections) = seasonSections(season, photo: photo, choices: choices)
        let definition = configuration.seasons.definition(season)
        let metal = choices.metal ?? Metal.best(for: traits)
        // A chosen metal is the very swatch the metals round showed, which is drawn from the photo.
        let bestMetal = choices.metal != nil ? metal.swatch(photo) : metal.swatch(traits)

        let examples = [
            sections.accents.first { $0.id == "accent.jewel" } ?? sections.accents.first,
            sections.mainColors.first { $0.id == "main.earth" } ?? sections.mainColors.first,
            sections.accents.first { $0.id == "accent.bright" } ?? sections.accents.last,
        ].compactMap { $0?.name }
        let colours = Wording.list(examples)
        let qualities = Wording.qualities(traits)
        let undertoneUnknown = photo.temperature == nil && choices.temperature(configuration.seasons.decision) == nil
        let headline: String = switch context {
        case .direct:
            "As a \(season.name), your palette is \(qualities): colours like \(colours) should make your skin glow."
        case .photo:
            "From your photo, \(season.name) looks likely: \(qualities) colours like \(colours), which the draping rounds will confirm."
        case .choices(let basis):
            basis == .yourChoices
                ? "Your own eyes chose \(season.name): \(qualities) colours like \(colours) should make your skin glow."
                : "Your choices so far point to \(season.name): \(qualities) colours like \(colours) should make your skin glow."
        }

        let finish = traits.isSoft
            ? "; brushed or antique finishes suit your soft colouring"
            : traits.isClear ? "; polished, high-shine finishes suit your clear colouring" : ""
        let metalName = Wording.capitalized(bestMetal.name)
        let metalNote: String = if choices.metal != nil {
            "You chose \(bestMetal.name) as the most natural on you, so it leads your jewellery and finishes\(finish)."
        } else if undertoneUnknown {
            "Your photo couldn't show your undertone, so hold gold and silver side by side in the metals round; \(bestMetal.name) suits \(season.name) until then."
        } else {
            "\(metalName) \(metal.character) that echoes \(Wording.trait(traits.family)), so it should look like it belongs on you\(finish)."
        }

        return PersonalPalette(
            season: season,
            tagline: definition.tagline,
            headline: headline,
            neutrals: sections.neutrals,
            mainColors: sections.mainColors,
            accents: sections.accents,
            avoid: sections.avoid,
            bestMetal: bestMetal,
            metalNote: metalNote,
            lipFamilies: sections.lipFamilies,
            blushFamilies: sections.blushFamilies
        )
    }
}
