# Nuanced

A personal iOS app (working name) for colour analysis and makeup matching. This repo currently holds
only the first piece: `FaceScan`, a Swift package that measures skin, lip, eye and hair colour from a
face photo. The app itself comes later.

## FaceScan

`Packages/FaceScan`. Apple frameworks only (Vision, CoreGraphics, ImageIO, CoreText). iOS 17 / macOS 14.

```swift
// From a Task, use the async version: concurrent synchronous scans inside tasks can deadlock in Vision.
let result = try await FaceScanner().scan(cgImage, orientation: exifOrientation)
result.skin?.combined.lab      // CIELAB (D65), plus .hex, .sampleCount, .spread
result.lips?.isTwoTone         // upper lip darker *and* browner than the lower
result.eyes?.iris
result.hair                    // nil when it can't be told apart or isn't there
result.issues                  // reasons to ask for a retake
result.regions                 // where it measured, in image pixels (top-left origin)
let annotated = try FaceScanAnnotator.annotate(cgImage, orientation: exifOrientation, result: result)
```

The photo is converted once to upright 8-bit sRGB; colours are summarised with medians in CIELAB.
Every threshold lives in `FaceScanConfiguration` and is provisional: it has not been validated
against labelled photos.

## Commands

From `Packages/FaceScan`:

```sh
swift test
swift run facescan <photo> [--annotate out.png] [--json]
```

Test photos are public-domain NASA portraits; see `Tests/FaceScanTests/Fixtures/SOURCES.md`.
