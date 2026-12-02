# Palette

Nuanced's draping session: from a `PersonalColorProfile` (ToneProfile) it runs the rounds an in-person
colour analyst would, decides which of the twelve seasons is the person's from their own choices, and
builds that season's palette for their depth. Pure logic, no UI. Swift 6, iOS 17 / macOS 14, no third-party
dependencies; uses `LabColor` from `../FaceScan` and the profile from `../ToneProfile`.

## A session

```swift
let planner = DrapingPlanner()
let plan = planner.plan(for: profile, confirmedDepth: confirmed)   // confirmed: nil, or the step they chose

show(plan.opener)                       // one colour that clearly fights them, then ones that suit; decides nothing
var choices: [DrapeChoice] = []
while let round = planner.nextRound(for: profile, confirmedDepth: confirmed, choices: choices) {
    if let id = pick(round) {                                   // metals, warm or cool, light or deep,
        choices.append(DrapeChoice(roundID: round.id, chosenColorID: id))   // soft or bright, then a face-off
    } else {                                                    // if two seasons are close
        choices.append(.skipped(roundID: round.id))
    }
}
// Pass the same choices, skips included, everywhere.
if let verdict = planner.verdict(for: profile, confirmedDepth: confirmed, choices: choices) {  // season, runner-up, reasons
    let palette = planner.palette(for: verdict.season, profile: profile, confirmedDepth: confirmed)
    // or planner.palette(for: profile, confirmedDepth:, choices:) (nil exactly when verdict is) to apply
    // their chosen metal and contrast too
} else {
    // No result: say so rather than naming a season
}
let photoGuess = planner.predictedSeason(for: profile, confirmedDepth: confirmed)  // nil when the photo has no
                                                                                   // estimate; show only after they've chosen
```

A round comes back from `nextRound` until it has a choice or a skip, `DrapeChoice.skipped(roundID:)`. A
skip moves the session on and says nothing about the person: it adds nothing to the season, the face-off
or the basis, and a later pick for the same round replaces it (as a later skip replaces a pick). Round ids
are `opener`, `metals`, `undertone`, `depth`, `chroma`, `contrast` and `faceoff`; colour ids are stable
(`undertone.warm`, `metal.gold`, `faceoff.softAutumn.1`, ...).

## How it decides

Each season is a point on three axes, each −1...1: temperature (cool–warm), value (light–deep) and chroma
(soft–bright). The person's choices place them on each axis (warm or cool and the metal vote together on
temperature); the photo's reading only fills axes not compared (not shown yet, or skipped) and breaks
ties. The nearest season wins; when the two nearest are close, a face-off of their most distinctive colours
settles it. A face-off only comes when the person's own picks set all three axes, never when it would
hinge on the photo's reading of a skipped one.

- `basis` is `yourChoices` only when their picks set all three axes, `photoEstimate` when they set none,
  and `both` otherwise.
- `runnerUp` is a close second or `nil`: after a face-off, the other season in it; otherwise the next
  nearest when it's within the face-off margin (`faceOffBelowMargin`) and not tied with another season.
- When nothing separates the two nearest seasons except their order in the list, there's no result:
  `predictedSeason` and `verdict` return `nil` rather than name one. They also return `nil` when the photo
  couldn't read an undertone and nothing was chosen.

The metals round offers gold, silver, rose gold and bronze to everyone, at every depth: one for each
temperature the warm-or-cool round offers, voting as it does. Depth only tunes a metal's shade.

Value is never read from skin depth, which is what sends nearly every Black and brown person to Deep Autumn
or Deep Winter in naive analysis. The light-or-deep drapes are set relative to the person's own depth, the
photo's lean on that axis comes from contrast alone, and the tests check that deep and ultra-deep skin reach
all twelve seasons across choice patterns.

## The season data

`Sources/Palette/Resources/seasons.json`, loaded by `SeasonData.bundled` and validated on load:

- `seasons`: one entry per season with `temperature`, `value`, `chroma` (−1...1), `contrast`
  (`low`/`medium`/`high`), a `tagline`, and optional `colours` (`referenceDepth` plus `neutrals`,
  `mainColors`, `accents`, `avoid`, `lipFamilies`, `blushFamilies` as `{ "name", "hex" }` lists). Without
  `colours`, the palette is computed in CIELAB/LCh from the axes; with them, the given swatches are used and
  moved in L* toward the person's depth.
- `decision`: axis weights, vote weights, the photo's tie-break share, the contrast-only value lean, the
  face-off margin, the value centres and how far palettes follow the person's depth.

To drop in the design spec's values, replace that file (keeping the format), or set
`PaletteConfiguration.seasons` from `SeasonData(json:)`. `swift test` checks the properties that must still
hold. Colour-building values (hue poles, chroma, lightness spreads, avoid hues, makeup hues) are in
`PaletteConfiguration`.

## What is not proven

Every value is **provisional**: colour-analysis convention and first-principles colour harmony, not data.
Nothing here has been checked against people's own judgement of what suits them, the photo profile it
starts from is itself an unvalidated estimate, the colour names are nearest matches to a hand-made list,
and the metal swatches are typical renderings set by eye. The tests prove the engine keeps its promises
(choices decide, every season reachable, palettes match their season's axes, kind wording); they say
nothing about whether the colours actually flatter anyone.
