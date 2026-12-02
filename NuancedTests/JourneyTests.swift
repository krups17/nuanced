import FaceScan
import Foundation
import SwiftUI
import Testing
import ToneProfile
@testable import Nuanced

struct ProfileWordingTests {
    private func profile(_ sample: String, _ edit: (inout [String: Any]) -> Void = { _ in }) throws -> PersonalColorProfile {
        try ToneProfiler().profile(Samples.result(sample, edit))
    }

    @Test(arguments: ["portrait-1", "portrait-6"])
    func readingComesFromTheProfile(sample: String) throws {
        let profile = try profile(sample)
        let reading = ProfileWording.reading(profile)
        #expect(reading.depth == profile.depth.level)
        #expect(reading.deeper == profile.depth.deeper)
        #expect(reading.lighter == profile.depth.lighter)
        switch reading.undertone {
        case .stated(let name, _):
            #expect(profile.undertone.isStated)
            #expect(name.lowercased().hasPrefix(profile.undertone.family.name))
            #expect(reading.colouring != nil)
        case .unclear:
            #expect(!profile.undertone.isStated)
            #expect(reading.colouring == nil)
        }
    }

    @Test func depthWordsAvoidFair() {
        for level in DepthLevel.allCases {
            #expect(!ProfileWording.word(for: level).contains("fair"))
        }
        #expect(Set(DepthLevel.allCases.map(ProfileWording.word)).count == DepthLevel.allCases.count)
    }

    private func reading(depth: DepthLevel, deeper: DepthLevel?, lighter: DepthLevel?) -> ProfileReading {
        ProfileReading(
            skin: LabColor(l: 40, a: 12, b: 18), depth: depth, deeper: deeper, lighter: lighter, depthNote: nil,
            undertone: .unclear(reason: "x"), colouring: nil
        )
    }

    @Test func confirmingASteppedDepth() {
        let r = reading(depth: .deep, deeper: .veryDeep, lighter: .mediumDeep)
        #expect(ProfileWording.confirm(.asSeen, for: r) == DepthConfirmation(choice: .asSeen, level: .deep))
        #expect(ProfileWording.confirm(.deeper, for: r).level == .veryDeep)
        #expect(ProfileWording.confirm(.lighter, for: r).level == .mediumDeep)
        #expect(ProfileWording.stepLabel(.deeper, for: r) == "A step deeper: very deep")
        #expect(ProfileWording.depthAcknowledgement(ProfileWording.confirm(.deeper, for: r), from: r)
            == "Noted: very deep, a step deeper than the photo showed.")
    }

    /// The scale is open-ended at both ends, so "deeper than ultra deep" keeps ultra deep and says so.
    @Test func confirmingPastTheEndOfTheScale() {
        let r = reading(depth: .ultraDeep, deeper: nil, lighter: .extraDeep)
        let confirmation = ProfileWording.confirm(.deeper, for: r)
        #expect(confirmation.level == .ultraDeep)
        #expect(ProfileWording.stepLabel(.deeper, for: r) == "Deeper than this")
        #expect(ProfileWording.depthAcknowledgement(confirmation, from: r) == "Noted: deeper than ultra deep.")
    }

    @Test func unclearUndertoneNamesTheModelGapAsOurs() {
        let reason = ProfileWording.unclearReason([.outsideReference])
        #expect(reason.contains("gap on our side"))
        #expect(ProfileWording.unclearReason([.outsideReference, .colorCast]).contains("Coloured light"))
        #expect(!ProfileWording.unclearReason([]).isEmpty)
    }

    @Test func blackAndWhitePhotoAsksForColour() throws {
        #expect(throws: ToneProfileError.noColor) {
            try profile("portrait-1") { $0["issues"] = ["noColor"] }
        }
        #expect(ProfileWording.failure(ToneProfileError.noColor, issues: []).title == "Use a colour photo")
        #expect(ProfileWording.failure(ToneProfileError.skinNotMeasured, issues: []).title == "Your skin couldn't be measured")
    }

    @Test func portraitWordsAreKind() throws {
        let profile = try profile("portrait-6")
        let words = ProfileWording.portraitWords(profile, depth: .fair, undertoneAgreed: nil).joined(separator: " ")
        #expect(words.hasPrefix("very light skin"))
        #expect(!words.contains("fair"))
    }

    /// After "Not sure this is me", the portrait and profile home leave out the undertone and the
    /// colouring read from the same signal; depth and contrast stay.
    @Test func anUndertoneTheyRejectedIsLeftOut() throws {
        let profile = try profile("portrait-1")
        try #require(profile.undertone.isStated)
        let undertone = "\(profile.undertone.family.name) undertone"
        let colouring = ProfileWording.colouring(profile.chroma.label).lowercased()
        for answer in [nil, true] as [Bool?] {
            let words = ProfileWording.portraitWords(profile, depth: .deep, undertoneAgreed: answer)
            #expect(words.contains(undertone) && words.contains(colouring), "\(String(describing: answer))")
        }

        let full = ProfileWording.portraitWords(profile, depth: .deep, undertoneAgreed: nil)
        let rejected = ProfileWording.portraitWords(profile, depth: .deep, undertoneAgreed: false)
        #expect(rejected == full.filter { $0 != undertone && $0 != colouring && $0 != "slight olive lean" })
        #expect(rejected.first == "\(ProfileWording.word(for: .deep)) skin")
        #expect(!rejected.joined().contains("undertone") && !rejected.joined().contains("colouring"))
    }
}

struct NoticedItemsTests {
    private func items(_ sample: String = "portrait-1", _ edit: (inout [String: Any]) -> Void = { _ in }) throws -> [NoticedItem] {
        let result = try Samples.result(sample, edit)
        return NoticedItems.make(result: result, profile: try? ToneProfiler().profile(result))
    }

    /// Forehead and cheek lightness in the sample, replaced.
    private func skin(forehead: Double, left: Double, right: Double, leftIncluded: Bool = true) -> (inout [String: Any]) -> Void {
        { json in
            var skin = json["skin"] as! [String: Any]
            var regions = skin["regions"] as! [[String: Any]]
            for index in regions.indices {
                var reading = regions[index]["reading"] as! [String: Any]
                var lab = reading["lab"] as! [String: Any]
                switch regions[index]["region"] as! String {
                case "forehead": lab["l"] = forehead
                case "leftCheek":
                    lab["l"] = left
                    regions[index]["isIncluded"] = leftIncluded
                case "rightCheek": lab["l"] = right
                default: break
                }
                reading["lab"] = lab
                regions[index]["reading"] = reading
            }
            skin["regions"] = regions
            json["skin"] = skin
        }
    }

    @Test func twoToneLipsComeFirstWithTheLipsLit() throws {
        let first = try #require(try items("portrait-1").first)
        #expect(first.id == .twoToneLips)
        #expect(first.regions == [.upperLip, .lowerLip])
        #expect(first.nuance == Nuance(kind: .twoToneLips, area: .lips, source: .scan))
    }

    @Test func noLipItemWhenLipsAreEven() throws {
        let fair = try items("portrait-6")
        #expect(!fair.contains { $0.id == .twoToneLips })
    }

    @Test func contrastOnlyWhenHighOrLowAndTrusted() throws {
        for sample in ["portrait-1", "portrait-6"] {
            let result = try Samples.result(sample)
            let profile = try ToneProfiler().profile(result)
            let expected = profile.contrast.map { $0.level != .medium && profile.confidence.contrast?.level != .low } ?? false
            #expect(NoticedItems.make(result: result, profile: profile).contains { $0.id == .contrast } == expected, "\(sample)")
        }
        // No profile, no contrast claim.
        #expect(!NoticedItems.make(result: try Samples.result(), profile: nil).contains { $0.id == .contrast })
    }

    @Test func foreheadOnlyWhenItDiffersFromBothCheeks() throws {
        let deeper = try items("portrait-6", skin(forehead: 70, left: 78, right: 76))
        let item = try #require(deeper.first { $0.id == .foreheadDeeper })
        #expect(item.nuance == Nuance(kind: .unevenTone, area: .forehead, source: .scan))

        let lighter = try items("portrait-6", skin(forehead: 84, left: 78, right: 76))
        #expect(lighter.contains { $0.id == .foreheadLighter })
        // Deeper than one cheek only: that's light falling on one side.
        let oneSide = try items("portrait-6", skin(forehead: 70, left: 78, right: 71))
        #expect(!oneSide.contains { $0.id == .foreheadDeeper })
        // A cheek the engine left out is never compared.
        let leftOut = try items("portrait-6", skin(forehead: 70, left: 78, right: 76, leftIncluded: false))
        #expect(!leftOut.contains { $0.id == .foreheadDeeper })
    }

    @Test func noTextureIsEverClaimed() throws {
        for item in try items("portrait-1") + items("portrait-6") {
            let kind = item.nuance?.kind
            #expect(kind != .fineLines && kind != .visiblePores && kind != .textureOrScarring && kind != .dryness)
        }
    }

    @Test func stepsAdvanceOneAnswerAtATime() throws {
        var steps = NoticedSteps(try items("portrait-1"))
        let count = steps.items.count
        #expect(count >= 1)
        #expect(steps.position == "1 of \(count)")
        let line = steps.answer(agrees: true)
        #expect(line == steps.items[0].acknowledgement)
        #expect(steps.confirmedNuances == [Nuance(kind: .twoToneLips, area: .lips, source: .scan)])
        while !steps.isFinished { #expect(steps.answer(agrees: false) == NoticedItems.declined) }
        #expect(steps.answer(agrees: true) == nil)
        #expect(steps.confirmedNuances.count == 1)
    }

    @Test func skippingRecordsNothing() throws {
        var steps = NoticedSteps(try items("portrait-1"))
        steps.skipRest()
        #expect(steps.isFinished)
        #expect(steps.confirmedNuances.isEmpty)
    }
}

struct FaceProjectionTests {
    private let view = CGSize(width: 402, height: 874)
    private let insets = EdgeInsets(top: 140, leading: 32, bottom: 320, trailing: 32)

    private func box(_ result: FaceScanResult, _ kinds: RegionKind...) throws -> CGRect {
        try #require(FaceProjection.bounds(result.regions.filter { kinds.contains($0.kind) }.flatMap(\.outline)))
    }

    /// Every measured area lands inside the part of the screen the controls don't cover.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func theFaceFitsTheVisibleArea(sample: String) throws {
        let result = try Samples.result(sample)
        let projection = FaceProjection(result: result, viewSize: view, insets: insets)
        let visible = projection.visible.insetBy(dx: -0.5, dy: -0.5)
        for region in result.regions where region.kind != .leftEyeWhite && region.kind != .rightEyeWhite {
            for point in region.outline {
                #expect(visible.contains(projection.point(point)), "\(region.kind) \(point)")
            }
        }
        // A point maps the same way the photo is drawn.
        let frame = projection.imageFrame
        let corner = projection.point(CGPoint(x: projection.imageSize.width, y: projection.imageSize.height))
        #expect(abs(corner.x - frame.maxX) < 0.001 && abs(corner.y - frame.maxY) < 0.001)
    }

    /// Before layout settles a view can be zero-sized, or smaller than its insets; every frame drawn
    /// from the projection must still be finite and non-negative.
    @Test(arguments: [CGSize.zero, CGSize(width: 10, height: 10), CGSize(width: 402, height: 300)])
    func degenerateViewsStillGiveValidFrames(size: CGSize) throws {
        let result = try Samples.result("portrait-1")
        let projection = FaceProjection(result: result, viewSize: size, insets: insets)
        let frame = projection.imageFrame
        for value in [frame.minX, frame.minY, frame.width, frame.height, projection.scale] {
            #expect(value.isFinite, "\(size): \(frame)")
        }
        #expect(frame.width >= 0 && frame.height >= 0)
        for points in projection.anchors(for: result).values {
            for point in points { #expect(point.x.isFinite && point.y.isFinite) }
        }
    }

    @Test func anchorsSitOnTheirAreas() throws {
        let result = try Samples.result("portrait-1")
        let projection = FaceProjection(result: result, viewSize: view, insets: insets)
        let anchors = projection.anchors(for: result)

        let leftEye = projection.rect(try box(result, .leftEyeWhite, .leftIris))
        let underEye = try #require(anchors[.underEyes]?.first)
        #expect(abs(underEye.x - leftEye.midX) < 0.001)
        #expect(underEye.y > leftEye.maxY)

        let rightCheek = projection.rect(try box(result, .rightCheek))
        #expect(anchors[.cheeks]?.first == CGPoint(x: rightCheek.midX, y: rightCheek.midY))

        let lips = projection.rect(try box(result, .upperLip, .lowerLip))
        #expect(anchors[.lips] == [CGPoint(x: lips.midX, y: lips.midY)])
        let corner = try #require(anchors[.aroundMouth]?.first)
        #expect(corner.x < lips.minX && corner.y > lips.maxY)
        #expect(anchors.count == FaceArea.allCases.count - 1)  // all but "whole face"
    }
}

struct JourneyStateTests {
    private func option(_ id: String) throws -> NuanceOption {
        try #require(JourneyState.option(id: id))
    }

    @Test func togglingAcknowledgesThenUndoes() throws {
        var state = JourneyState(noticed: [])
        let dry = try option("cheeks.dry")
        #expect(state.toggle(dry) == dry.acknowledgement)
        #expect(state.isSelected(dry))
        #expect(state.selectedCount(in: .cheeks) == 1)
        #expect(state.toggle(dry) == nil)
        #expect(state.nuances.isEmpty)
    }

    /// Two-tone lips seen in the scan, tapped on the lips and picked as a chip is one nuance, from the scan.
    @Test func theSameNuanceIsKeptOnce() throws {
        let result = try Samples.result("portrait-1")
        var state = JourneyState(noticed: NoticedItems.make(result: result, profile: nil))
        state.steps.answer(agrees: true)
        state.toggle(try option("lips.twoTone"))
        state.toggle(try option("chip.twoTone"))
        state.toggle(try option("underEyes.deeper"))
        #expect(state.nuances == [
            Nuance(kind: .twoToneLips, area: .lips, source: .scan),
            Nuance(kind: .underEyeDarkness, area: .underEye, source: .user),
        ])
    }

    @Test func declinedScanItemsDontCountButTheirTapsDo() throws {
        let result = try Samples.result("portrait-1")
        var state = JourneyState(noticed: NoticedItems.make(result: result, profile: nil))
        state.steps.answer(agrees: false)
        state.toggle(try option("lips.twoTone"))
        #expect(state.nuances == [Nuance(kind: .twoToneLips, area: .lips, source: .user)])
    }

    /// Free text is kept as written and never becomes a nuance.
    @Test func ownWordsAreStoredNotInterpreted() {
        var state = JourneyState(noticed: [])
        state.ownWords = "  Foundation always turns orange and my lips are two-tone  "
        #expect(state.trimmedOwnWords == "Foundation always turns orange and my lips are two-tone")
        #expect(state.nuances.isEmpty)
        state.ownWords = " \n "
        #expect(state.trimmedOwnWords == nil)
    }

    /// A rescan starts from what they saved: their words, to edit, and a "not me" on the undertone that
    /// only their own answer changes.
    @Test func aRescanStartsFromTheirSavedAnswers() throws {
        var saved = PersonalProfile(now: .now, scan: ScanRecord(date: .now, result: try Samples.result(), colourProfile: nil))
        saved.ownWords = "Ashy shades"
        saved.undertoneAgreed = false
        var state = JourneyState(noticed: [], continuing: saved)
        #expect(state.ownWords == "Ashy shades" && state.editsSavedWords)
        #expect(state.undertoneAgreed == false && state.undertoneSetAsideBefore)
        state.answerUndertone(agreed: true)
        #expect(state.undertoneAgreed == true && !state.undertoneSetAsideBefore)
        state.answerUndertone(agreed: false)
        #expect(state.undertoneAgreed == false && !state.undertoneSetAsideBefore, "now this journey's own answer")

        saved.ownWords = nil
        saved.undertoneAgreed = true
        let agreedBefore = JourneyState(noticed: [], continuing: saved)
        #expect(agreedBefore.ownWords.isEmpty && !agreedBefore.editsSavedWords)
        #expect(agreedBefore.undertoneAgreed == nil && !agreedBefore.undertoneSetAsideBefore)

        let new = JourneyState(noticed: [])
        #expect(new.ownWords.isEmpty && !new.editsSavedWords && new.undertoneAgreed == nil && !new.undertoneSetAsideBefore)
    }

    @Test func chipsAreTheOnlyMappedExamples() throws {
        var state = JourneyState(noticed: [])
        state.toggle(try option("chip.blush"))
        #expect(state.nuances == [Nuance(kind: .other, source: .user, detail: "Blush disappears on me")])
    }
}
