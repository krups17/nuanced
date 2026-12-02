# Nuanced

A personal iOS app for colour analysis and makeup recommendations that get the details right: the small
"nuances" standard advice misses, especially for people of colour.

## What the app does today

1. **Scan.** Take a selfie with the front camera (with live guidance), or choose a photo. Everything is
   measured on the phone; photos are never uploaded.
2. **Your colours.** Skin, top and bottom lip, eyes and hair, each named in words with its hex, and the
   measured areas outlined on the photo.
3. **Your profile.** Depth and undertone shown as "here's what we see", confirmed with one tap
   ("That's me", or a step deeper or lighter). If the photo can't support an undertone, it says so.
   **Draping** follows (`Nuanced/Draping`): fabric colours under your face in your own photo, ending in
   one of twelve seasons with its palette. It's skipped only when the photo gave no colour profile.
4. **What we noticed.** One observation at a time on your own photo (two-tone lips, contrast, a forehead
   that reads deeper or lighter than both cheeks), each answered with "That's me" or "Not quite".
5. **Tell us more.** Touch an area of your face (under-eyes, cheeks, forehead, lips, around the mouth, or
   the whole face) to pick from two or three plainly worded options. Only what you touch is asked about.
6. **In your own words.** "What does makeup never get right for you?", with example chips. Your text is
   kept as written; only the chips are turned into nuances.
7. **Your portrait.** One card with your colours and nuances, then "Save my profile": an optional
   nickname, and whether to keep the photo as your picture (off by default).
8. **My profile.** Where a returning person lands, headed by their name and season: their picture or
   initials, "My palette" (with their metal, a close second if any, and "Redo my draping"), "Things makeup
   should know about me" (remove any, or add and change them), "My recommendations", "What my photo
   measured" and "My scans".
9. **My recommendations.** Products matched on the phone to your colours and nuances, by category and for
   Canada or the US (`Nuanced/Recommendations`, using `Packages/Recs`). For now these come from a sample
   catalogue of made-up products, and the screen says so.
   "Make it mine" sets a nickname, picture, pastel theme and sticker with a live preview. Scanning again
   updates the measurements and keeps confirmed choices and nuances; a different depth is asked about
   before it replaces the one you confirmed. "Delete my profile and photo" removes everything.

The profile is stored only on the phone (`Application Support/Profile`: `profile.json`, plus
`avatar.jpg` only while the photo is kept), written atomically with complete-unless-open file protection.
The format is versioned and tolerant: unknown or missing values fall back to defaults instead of failing.

Scanning needs a real iPhone: Vision's face models don't run correctly in the iOS Simulator.

## Layout

- `Nuanced.xcodeproj`, `Nuanced/` (app), `NuancedTests/`, `NuancedUITests/` (a screenshot tour that only
  runs when asked).
- `Packages/FaceScan`: photo in, skin, lip, eye and hair colour out (Vision, CIELAB).
- `Packages/ToneProfile`: turns a scan into a colour profile (depth, undertone family, contrast…).
- `Packages/Recs`: on-device matching against a product catalogue (the app uses its sample catalogue
  for now). `supabase/`: the backend that will serve the live catalogue.
- `docs/research`: the nuance research behind the wording.
- `Nuanced/Fonts`: Fredoka (titles) and Nunito (text), bundled under the SIL Open Font License (the
  licence files sit next to the fonts).

## Commands

From the repo folder:

```sh
# Build and test the app (pick any iOS 27.2 simulator)
xcodebuild test -project Nuanced.xcodeproj -scheme Nuanced -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' -only-testing:NuancedTests
# Device build check
xcodebuild build -project Nuanced.xcodeproj -scheme Nuanced -destination 'generic/platform=iOS'
# A package's own tests
swift test --package-path Packages/FaceScan
```

The Simulator can't scan, so to demo the results and the journey there, pair a photo with FaceScan's
output measured on the Mac (debug builds only):

```sh
swift run --package-path Packages/FaceScan facescan photo.jpg --json > result.json
xcrun simctl launch booted com.krups17.nuanced -NuancedSamplePhoto "$PWD/photo.jpg" -NuancedSampleResult "$PWD/result.json"
# add -NuancedDemoJourney YES to fill in sample answers and open the portrait
# add -NuancedResetProfile YES to start as a new person (deletes the saved profile)
```

Test photos are public-domain NASA portraits; see
`Packages/FaceScan/Tests/FaceScanTests/Fixtures/SOURCES.md`.
