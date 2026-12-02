# Recs

Nuanced's on-device makeup matching. The app downloads a shared catalogue (no personal data goes up) and
matches the person against it on the phone, with no AI and no per-person server call. The catalogue is
researched and refreshed on a schedule by `supabase/functions/refresh-catalogue`. Swift 6, iOS 17 / macOS 14,
no third-party dependencies; uses `LabColor` from `../FaceScan` and the profile from `../ToneProfile`.

## Using it

```swift
// Once, e.g. in the app's environment:
let repository = CatalogueRepository(
    source: SupabaseCatalogueSource(projectURL: projectURL, apiKey: anonOrPublishableKey),
    store: CatalogueStore(directory: applicationSupport.appending(path: "Catalogue")))

// Per screen:
let snapshot = try await repository.catalogue(for: .lips, market: .canada)    // stored copy, refreshed when older than 3 days
let person = MatchProfile(profile: personalColorProfile,                    // ToneProfile's PersonalColorProfile
                          confirmedDepth: confirmedDepth,                    // nil until the person confirms; or p.depth.lighter / .deeper
                          nuances: nuancesTheyToldUs)                        // two-tone lips from the scan are added automatically
let result = CatalogueMatcher().match(snapshot.products, for: person, category: .lips, market: .canada)

result.recommendations      // best first; ranges that don't make their shade come last as .skip
result.yourNude             // lips: their own lip colour, in words with the hex
result.notes                // depth not confirmed, undertone unclear, lips not measured, nothing found
let r = result.recommendations[0]
r.shade, r.otherShades      // the best shade (nil when there's none to suggest) and up to two more
r.verdict, r.confidence     // .great / .good / .caution / .skip; .high / .medium / .low
r.reasons                   // plain language, most important first; colours always in words with the hex
r.nuanceFits                // one per nuance of theirs that applies here: suited, workable, conflicts, no evidence
r.findings, r.reportedFlags // the colour check's findings and what wearers report about the shade
r.range?.summary            // "This range has 2 shades near yours." / "This range doesn't make your shade."
r.lipOpacity                // every lip product: opacity, a plain statement, and a warning when it likely won't show
r.offer                     // price and allow-listed buy links in their market (the list can be empty)
```

`snapshot.isStale` is true when the download failed and the stored copy is older than `maxAge`;
`snapshot.problems` says why, for logs. With nothing stored and no connection, `catalogue(for:market:)`
throws `CatalogueError.unavailable`. `repository.refresh(category:market:)` downloads regardless of age.

For previews and tests: `RecsSamples.catalogue` (a hand-written sample in the exact download format; the
brands, shades, prices and pages are fictional and every research note starts with "SAMPLE DATA.") and
`FakeCatalogueSource`.

## How matching works

- Only products of the chosen category, sold in the person's market and not stale, are considered.
- `ShadeJudge` compares each shade's colour with the person's own skin and lips in CIELAB: too light or too
  deep, runs warm or cool (from the direction of the hue shift, so a pink shade isn't called warm just for
  being saturated), ashy or chalky, may not show, how a sheer lip colour reads over each lip, and whether a
  colour corrector is in the family usually used at their depth (`CorrectorGuide`).
- Foundation, skin tint, powder and concealer are matched to depth: only shades near the skin count. If none
  is, the product gets `.skip` with no shade, and the reason says whether the range doesn't make their shade
  (the research knows the whole range, or it has no deep shades and they're deep) or only that none of the
  shades the app knows are near. A match is never forced.
- Undertone is ToneProfile's family. When it isn't stated, only depth is compared, nothing is rated above
  good, and the result says so. Olive is its own family: shades are compared with the person's own hue, so a
  pinker brown reads cool on olive skin.
- While depth is the photo's estimate, shades a step lighter or deeper also count as near, nothing is rated
  above good, and confidence is one step lower. Confirming a neighbouring step moves the skin lightness into
  that step before matching.
- `NuanceRules` lowers a verdict to caution when the formula works against a nuance (a thick corrector with
  fine lines under the eyes, a drying matte liquid lipstick with dry lips…), as does a research note that
  found a conflict. Wearer reports on a shade (runs warm, ashy, white cast, sheer on deep lips) also mean
  caution.
- Great needs a colour known with at least medium confidence. No colour at all: good at most, low confidence,
  and a nudge to try a swatch.
- The order is fixed: verdict, then confidence, then (for depth-matched products) closeness, then id. The same
  catalogue and person always give the same list, whatever order the download came in.
- Every threshold is in `RecsJudgementConfiguration`, and all are provisional. Every rule compares a shade with
  the person's own colours, with the same tolerances at every depth.
- Wording is neutral: a nuance is a feature to plan around, never a flaw, and nothing reads as a diagnosis.
  Skin is always named as a brown or beige (`ColorNamer.skinName`).
- ToneProfile's redness, chroma and contrast readings aren't used by any rule yet.

## Downloading

`SupabaseCatalogueSource` reads `catalogue_products` with the shades embedded, through the project's REST API,
in pages of 200 ordered by id, leaving stale rows out. It sends the key as `apikey` and as a bearer token, the
same two headers supabase-js sends to the REST API without a signed-in user. A row this
build can't read (an unknown category, a missing field) is skipped and counted in `skippedRows`; enum values
it doesn't know decode as `.unknown`. `CatalogueStore` keeps one JSON file per category and market, written
atomically.

```sh
swift test
```
