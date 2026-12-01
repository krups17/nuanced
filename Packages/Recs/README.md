# Recs

Nuanced's side of makeup recommendations: the request and response models shared with the `recommend`
Edge Function (`supabase/`), an on-device colour check of each recommended shade, and nuance rules. Swift 6,
iOS 17 / macOS 14, no third-party dependencies. Uses `LabColor` from `../FaceScan`.

```swift
let request = RecRequest(depth: .extraDeep, depthConfirmed: true,
                         undertoneScore: 0.3, rednessScore: -0.2, chromaScore: -0.4, contrast: .high,
                         skinLab: profile.skin, upperLipLab: profile.lips?.upper, lowerLipLab: profile.lips?.lower,
                         nuances: [Nuance(kind: .twoToneLips, area: .lips, source: .scan)],
                         market: .canada, category: .lips)
let response = try await client.recommendations(for: request)        // any RecommendationClient
let recs = Reconciler().reconcile(response, for: request)            // [ReconciledRecommendation]
recs[0].verdict          // the model's verdict, lowered to .caution when the formula conflicts with a nuance
recs[0].colourCheck      // .agrees, .disagrees([why]), .notChecked, .notApplicable
recs[0].confidence       // lower when the colour maths and the model disagree
recs[0].explanations     // plain language; every colour named in words with its hex
```

- The model's shade colours come from the web and are often wrong, so `ShadeJudge` checks each one against
  the person's own skin and lip colours in CIELAB: runs warm or cool (from the direction of the hue shift,
  so a pink shade isn't called warm just for being saturated), too light or too deep, ashy or chalky, may not
  show, how a lip colour reads on each lip of two-tone lips, and whether a colour corrector suits their depth
  (`CorrectorGuide`).
- A judgement lists the flags it could actually decide (`evaluated`). With no lip reading, no stated
  undertone, or a colour too grey to compare hues, those flags are "can't tell", and a model flag about
  them isn't counted as a disagreement.
- `NuanceRules` lowers a verdict to caution when the formula works against a stated nuance, for example a
  thick corrector with fine lines under the eyes.
- Every threshold is in `RecsJudgementConfiguration`, and all are provisional. Every rule compares the shade
  with the person's own colours, using the same tolerances at every depth.
- User-facing wording is neutral: a nuance is a feature to plan around, never a flaw, and nothing reads as a
  diagnosis. Skin is always named as a brown or beige (`ColorNamer.skinName`).
- Response enums decode values this build doesn't know as `.unknown`, so a newer server can't break older
  app builds. The server reports rejected products only as `meta.dropped` (a count and reason codes).
- `FakeRecommendationClient` and `RecsSamples.response` (a hand-written response in the server's exact
  format, with fictional brands and URLs) are for previews and tests. Decode real responses with
  `RecsJSON.decoder()`.

## Mapping a ToneProfile

`Packages/ToneProfile` is still changing, so `RecRequest` is its own type, shaped after the current
`PersonalColorProfile` (`p`) so the mapping is one line per field. "Colour stated" means
`p.confidence.color.level != .low && !p.caveats.contains(.washedOut)`, the same test ToneProfile uses before it
names an undertone.

| `RecRequest` | From |
|---|---|
| `depth` | `Depth(rawValue: p.depth.level.rawValue)`: the same 10 level names |
| `depthConfirmed` | false for the scan's estimate; true once the person confirms it (or picks `p.depth.lighter` / `p.depth.deeper` instead) |
| `undertoneScore` | `p.undertone.score` when colour is stated, otherwise nil |
| `rednessScore` | `p.redness.score` when colour is stated, otherwise nil (negative olive, positive rosy) |
| `chromaScore` | `p.chroma.score` when colour is stated, otherwise nil |
| `contrast` | `p.contrast.map { ContrastLevel(rawValue: $0.level.rawValue) }`, nil when not measured |
| `skinLab` | `p.skin` |
| `upperLipLab`, `lowerLipLab` | `p.lips?.upper`, `p.lips?.lower` |
| `nuances` | `.twoToneLips` (area `.lips`, source `.scan`) when `p.lips?.isTwoTone`, plus whatever the person tells the app (source `.user`) and any future scan detectors (source `.scan`) |
| `market`, `category`, `budget` | the app's settings and the screen the person is on |

If ToneProfile renames a level or changes a score's sign or scale, change this mapping, not the wire format:
the server's buckets use ToneProfile's current thresholds (±0.4 slightly, ±1 clearly).

```sh
swift test
```
