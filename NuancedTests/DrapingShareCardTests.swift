import CoreGraphics
import FaceScan
import Foundation
import Testing
import UIKit
@testable import Nuanced

/// The palette card never carries their face unless they turn the photo on.
@MainActor
struct DrapingShareCardTests {
    private func result() throws -> DrapingResult {
        let script = DrapingSamples.script(.rich)
        return DrapingResult(verdict: try #require(script.verdict([])), palette: try #require(script.palette([])), choices: [])
    }

    /// A season from the photo alone is never shared as fact.
    @Test func theCardSaysWhenItIsThePhotosEstimate() throws {
        let estimate = try result()
        #expect(estimate.verdict.basis == .photoEstimate)
        #expect(PaletteCardContent(result: estimate, faceCrop: nil, includesPhoto: false).lead == "My photo suggests")

        // The same season and palette, decided by their own picks.
        let verdict = estimate.verdict
        let picked = DrapingResult(
            verdict: SeasonResult(season: verdict.season, runnerUp: verdict.runnerUp, confidence: 0.9, reasons: [], basis: .yourChoices),
            palette: estimate.palette, choices: []
        )
        #expect(PaletteCardContent(result: picked, faceCrop: nil, includesPhoto: false).lead == "I'm a")

        // Rendered for real, those words are the only difference, and it shows.
        let estimateCard = try #require(PaletteCardRenderer.render(PaletteCardContent(result: estimate, faceCrop: nil, includesPhoto: false))?.pngData())
        let pickedCard = try #require(PaletteCardRenderer.render(PaletteCardContent(result: picked, faceCrop: nil, includesPhoto: false))?.pngData())
        #expect(estimateCard != pickedCard)
    }

    private func solid(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, width: Int = 200, height: Int = 200) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    @Test func thePhotoIsLeftOutUnlessTheyAskForIt() throws {
        let face = try #require(solid(1, 0, 0))
        #expect(PaletteCardContent(result: try result(), faceCrop: face, includesPhoto: false).photo == nil)
        #expect(PaletteCardContent(result: try result(), faceCrop: face, includesPhoto: true).photo === face)
        #expect(PaletteCardContent(result: try result(), faceCrop: nil, includesPhoto: true).photo == nil)
    }

    /// Rendered for real: with the photo off, two different faces give the same image; with it on, they don't.
    @Test func theRenderedCardShowsNoFaceWhenOff() throws {
        let red = try #require(solid(1, 0, 0)), blue = try #require(solid(0, 0, 1))
        func png(_ face: CGImage, _ includes: Bool) throws -> Data {
            let image = try #require(PaletteCardRenderer.render(PaletteCardContent(result: try result(), faceCrop: face, includesPhoto: includes)))
            return try #require(image.pngData())
        }
        #expect(try png(red, false) == png(blue, false))
        #expect(try png(red, true) != png(blue, true))
        let card = try #require(PaletteCardRenderer.render(PaletteCardContent(result: try result(), faceCrop: nil, includesPhoto: false)))
        #expect(card.size.width == PaletteCardView.width)
        #expect(card.scale == 3)
    }

    @Test(arguments: ["portrait-1", "portrait-6"])
    func faceCropIsSquareAroundTheFace(sample: String) throws {
        let scan = try Samples.result(sample)
        let photo = try #require(solid(0.5, 0.5, 0.5, width: scan.imageWidth, height: scan.imageHeight))
        let crop = try #require(PaletteCardContent.faceCrop(photo: photo, scan: scan))
        #expect(abs(crop.width - crop.height) <= 2)
        #expect(crop.width < scan.imageWidth)
    }
}
