import CoreGraphics
import FaceScan
import Testing
@testable import Nuanced

struct MeasuredAreasTests {
    private func kinds(_ outlines: [MeasuredAreas.Outline]) -> [RegionKind] { outlines.map(\.region.kind) }

    @Test func outlinesOnlyWhatProducedAColour() throws {
        // portrait-1: shaved head, so no hair reading, but the hair region is still in `regions`.
        let result = try Samples.result("portrait-1")
        #expect(result.hair == nil)
        #expect(result.regions.contains { $0.kind == .hair })
        let outlined = kinds(MeasuredAreas.outlines(for: result))
        #expect(outlined == [.leftCheek, .rightCheek, .forehead, .chin, .upperLip, .lowerLip, .leftIris, .rightIris])
    }

    @Test func outlinesHairWhenMeasured() throws {
        let outlined = kinds(MeasuredAreas.outlines(for: try Samples.result("portrait-6")))
        #expect(outlined.contains(.hair))
        #expect(!outlined.contains(.leftEyeWhite))
        #expect(!outlined.contains(.rightEyeWhite))
    }

    @Test func dropsMissingFeatures() throws {
        let result = try Samples.result { json in
            json["lips"] = nil
            var eyes = json["eyes"] as! [String: Any]
            eyes["left"] = nil
            json["eyes"] = eyes
        }
        let outlined = kinds(MeasuredAreas.outlines(for: result))
        #expect(!outlined.contains(.upperLip))
        #expect(!outlined.contains(.lowerLip))
        #expect(!outlined.contains(.leftIris))
        #expect(outlined.contains(.rightIris))
    }

    @Test func marksSkinAreasLeftOutOfTheColour() throws {
        // portrait-1's chin is really left out by the engine; portrait-6 uses all four areas.
        #expect(MeasuredAreas.outlines(for: try Samples.result("portrait-1")).filter(\.isExcluded).map(\.region.kind) == [.chin])
        #expect(MeasuredAreas.outlines(for: try Samples.result("portrait-6")).allSatisfy { !$0.isExcluded })

        let result = try Samples.result("portrait-6") { json in
            var skin = json["skin"] as! [String: Any]
            var regions = skin["regions"] as! [[String: Any]]
            regions[3]["isIncluded"] = false  // chin
            skin["regions"] = regions
            json["skin"] = skin
        }
        let outlines = MeasuredAreas.outlines(for: result)
        #expect(outlines.filter(\.isExcluded).map(\.region.kind) == [.chin])
    }

    @Test func skipsSkinAreasWithNoReading() throws {
        let result = try Samples.result { json in
            var skin = json["skin"] as! [String: Any]
            var regions = skin["regions"] as! [[String: Any]]
            regions[2]["reading"] = nil  // forehead
            regions[2]["isIncluded"] = false
            skin["regions"] = regions
            json["skin"] = skin
        }
        #expect(!kinds(MeasuredAreas.outlines(for: result)).contains(.forehead))
    }

    /// portrait-6's hair arc to chin is taller than a 4:3 crop of the 819 px-wide photo allows.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func cropFramesEveryOutlineInsideTheImage(sample: String) throws {
        let result = try Samples.result(sample)
        let outlines = MeasuredAreas.outlines(for: result)
        let size = CGSize(width: result.imageWidth, height: result.imageHeight)
        let crop = MeasuredAreas.crop(around: outlines, imageSize: size, aspect: 4 / 3)

        #expect(CGRect(origin: .zero, size: size).contains(crop))
        #expect(crop == crop.integral)
        for point in outlines.flatMap(\.region.outline) {
            #expect(crop.contains(point), "\(point) outside \(crop)")
        }
    }

    @Test func cropUsesTheTargetAspectWhenThePhotoAllows() throws {
        let result = try Samples.result("portrait-1")
        let crop = MeasuredAreas.crop(
            around: MeasuredAreas.outlines(for: result),
            imageSize: CGSize(width: result.imageWidth, height: result.imageHeight),
            aspect: 4 / 3
        )
        #expect(abs(crop.width / crop.height - 4 / 3) < 0.01)
    }

    @Test func cropStaysInsideTheImageNearAnEdge() {
        let outline = MeasuredAreas.Outline(
            region: ScanRegion(kind: .forehead, outline: [CGPoint(x: 5, y: 5), CGPoint(x: 60, y: 40)], holes: []),
            isExcluded: false
        )
        let crop = MeasuredAreas.crop(around: [outline], imageSize: CGSize(width: 1000, height: 1000), aspect: 4 / 3)
        #expect(crop.minX == 0 && crop.minY == 0)
        #expect(crop.contains(CGPoint(x: 60, y: 40)))
    }

    @Test func cropGrowsTallerRatherThanCutAnOutline() {
        let outline = MeasuredAreas.Outline(
            region: ScanRegion(kind: .forehead, outline: [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 190)], holes: []),
            isExcluded: false
        )
        let size = CGSize(width: 100, height: 200)
        let crop = MeasuredAreas.crop(around: [outline], imageSize: size, aspect: 4 / 3)
        #expect(CGRect(origin: .zero, size: size).contains(crop))
        #expect(crop.contains(CGPoint(x: 10, y: 10)))
        #expect(crop.contains(CGPoint(x: 90, y: 190)))
        #expect(crop.height > crop.width)
    }

    @Test func cropWithNothingOutlinedIsTheWholeImage() {
        let size = CGSize(width: 300, height: 400)
        #expect(MeasuredAreas.crop(around: [], imageSize: size, aspect: 4 / 3) == CGRect(origin: .zero, size: size))
    }

    @Test func spokenSummaryNamesTheAreas() throws {
        let deep = MeasuredAreas.outlines(for: try Samples.result("portrait-1"))
        #expect(MeasuredAreas.spokenSummary(deep) == "Your photo, with the measured areas outlined: cheeks, forehead, chin, lips and eyes.")
        let fair = MeasuredAreas.outlines(for: try Samples.result("portrait-6"))
        #expect(MeasuredAreas.spokenSummary(fair).hasSuffix("lips, eyes and hair."))
        #expect(MeasuredAreas.spokenSummary([]) == "Your photo.")
    }

    /// After "Hide outlines", VoiceOver mustn't still say the areas are outlined.
    @Test func spokenSummaryFollowsTheOutlineToggle() throws {
        let outlines = MeasuredAreas.outlines(for: try Samples.result("portrait-1"))
        #expect(MeasuredAreas.spokenSummary(outlines, showingOutlines: false) == "Your photo.")
        #expect(MeasuredAreas.spokenSummary(outlines, showingOutlines: true).contains("outlined"))
    }
}

struct ResultsCopyTests {
    @Test func skinFooterListsTheAreasUsed() throws {
        let skin = try #require(try Samples.result("portrait-6").skin)
        #expect(ResultsCopy.skinFooter(skin) == "Combined from your cheeks, forehead and chin.")
    }

    @Test func skinFooterExplainsALeftOutArea() throws {
        let skin = try #require(try Samples.result("portrait-1").skin)
        #expect(ResultsCopy.skinFooter(skin) == "Combined from your cheeks and forehead. Your chin looked different from the rest, for example because of hair, a beard or glasses, so it wasn't counted.")
    }

    @Test func skinFooterExplainsLeftOutAreas() throws {
        let result = try Samples.result("portrait-6") { json in
            var skin = json["skin"] as! [String: Any]
            var regions = skin["regions"] as! [[String: Any]]
            regions[0]["isIncluded"] = false  // left cheek
            regions[3]["isIncluded"] = false  // chin
            skin["regions"] = regions
            json["skin"] = skin
        }
        let footer = ResultsCopy.skinFooter(try #require(result.skin))
        #expect(footer.hasPrefix("Combined from your one cheek and forehead."))
        #expect(footer.contains("Your left cheek (in photo) and chin looked different"))
        #expect(footer.hasSuffix("so they weren't counted."))
    }

    @Test func photoFooterMentionsDashesOnlyWhenThereAreSome() throws {
        let allUsed = ResultsCopy.photoFooter(MeasuredAreas.outlines(for: try Samples.result("portrait-6")))
        let chinLeftOut = ResultsCopy.photoFooter(MeasuredAreas.outlines(for: try Samples.result("portrait-1")))
        #expect(allUsed == "Outlines show where each colour was measured.")
        #expect(chinLeftOut == "Outlines show where each colour was measured. Dashed areas weren't counted in your skin colour.")
    }

    /// With nothing measured there's nothing outlined to explain and no colour to be "a little off".
    @Test func footersOnlyWhenSomethingWasMeasured() throws {
        let nothing = try Samples.result { json in
            json["skin"] = nil
            json["lips"] = nil
            json["eyes"] = nil
            json["hair"] = nil
        }
        let outlines = MeasuredAreas.outlines(for: nothing)
        #expect(outlines.isEmpty)
        #expect(ResultsCopy.photoFooter(outlines) == nil)
        #expect(ResultsCopy.retakeFooter(outlines) == nil)
        let measured = MeasuredAreas.outlines(for: try Samples.result())
        #expect(ResultsCopy.retakeFooter(measured) != nil)
    }

    @Test func naturalList() {
        #expect(ResultsCopy.naturalList([]) == "")
        #expect(ResultsCopy.naturalList(["a"]) == "a")
        #expect(ResultsCopy.naturalList(["a", "b"]) == "a and b")
        #expect(ResultsCopy.naturalList(["a", "b", "c"]) == "a, b and c")
    }

    @Test(arguments: RegionKind.allCases)
    func everyAreaHasAName(kind: RegionKind) {
        let name = ResultsCopy.areaName(kind)
        #expect(!name.isEmpty)
        #expect(name != kind.rawValue)
    }
}
