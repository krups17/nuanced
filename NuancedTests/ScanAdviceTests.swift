import FaceScan
import Testing
import ToneProfile
@testable import Nuanced

struct ScanAdviceTests {
    @Test(arguments: QualityIssue.allCases)
    func everyIssueHasFriendlyAdvice(issue: QualityIssue) {
        let advice = ScanAdvice(issue)
        #expect(!advice.title.isEmpty)
        #expect(!advice.advice.isEmpty)
        #expect(!advice.symbol.isEmpty)
        // No raw enum names, and British spelling throughout.
        for text in [advice.title, advice.advice] {
            let showsRawName = text.contains(issue.rawValue)
            let usesAmericanSpelling = text.lowercased().contains("color")
            #expect(!showsRawName, "\(text)")
            #expect(!usesAmericanSpelling, "\(text)")
        }
    }

    /// Lighting advice is about the light, never about how deep someone's skin is.
    @Test(arguments: QualityIssue.allCases)
    func adviceNeverBlamesSkinTone(issue: QualityIssue) {
        let advice = ScanAdvice(issue)
        let text = (advice.title + " " + advice.advice).lowercased()
        for phrase in ["too dark", "dark skin", "your skin is", "darker skin", "skin tone"] {
            #expect(!text.contains(phrase), "\(issue): \(text)")
        }
    }

    @Test func retakeTipsLeaveMissingReadingsToTheirSections() {
        let tips = ScanAdvice.retakeTips(for: [.underexposed, .eyesNotMeasurable, .unevenLighting, .lipsNotMeasurable, .skinNotMeasurable])
        #expect(tips.map(\.issue) == [.underexposed, .unevenLighting])
    }

    @Test func noIssuesMeansNoTips() {
        #expect(ScanAdvice.retakeTips(for: []).isEmpty)
    }

    /// FaceScan lists `colorCast` twice when grey skin and tinted eye whites both show it; the tips
    /// are a `ForEach` keyed by issue, so each must appear once.
    @Test func eachTipAppearsOnce() {
        let tips = ScanAdvice.retakeTips(for: [.colorCast, .skinNotMeasurable, .underexposed, .colorCast])
        #expect(tips.map(\.issue) == [.colorCast, .underexposed])
    }

    /// A black-and-white photo is stopped before the results (see `ScanFailure(result:)`), but the
    /// reasons still never contradict the issues they're given.
    @Test func everyMissingReadingNamesABlackAndWhitePhoto() {
        let issues: [QualityIssue] = [.noColor, .headTurned, .underexposed, .skinNotMeasurable, .eyesNotMeasurable, .lipsNotMeasurable]
        let reasons = [
            UnmeasuredReason.skin(issues: issues), UnmeasuredReason.lips(issues: issues),
            UnmeasuredReason.eyes(issues: issues), UnmeasuredReason.hair(issues: issues),
        ]
        for reason in reasons {
            #expect(reason.contains("black and white"), "\(reason)")
            for wrong in ["cheeks", "relaxed", "eyes open", "short hair", "head is turned", "too dim"] {
                #expect(!reason.contains(wrong), "\(reason)")
            }
        }
    }

    @Test func missingHairExplainsWhereItsMeasured() {
        #expect(UnmeasuredReason.hair(issues: []).contains("just above the forehead"))
        #expect(UnmeasuredReason.hair(issues: [.underexposed]).contains("just above the forehead"))
    }

    @Test func missingEyesUseTheMostSpecificCause() {
        #expect(UnmeasuredReason.eyes(issues: [.underexposed, .headTurned]).contains("head is turned"))
        #expect(UnmeasuredReason.eyes(issues: [.faceTooSmall]).contains("small in the photo"))
        #expect(UnmeasuredReason.eyes(issues: [.eyesNotMeasurable]) == ScanAdvice(.eyesNotMeasurable).advice)
        #expect(UnmeasuredReason.eyes(issues: []) == ScanAdvice(.eyesNotMeasurable).advice)
    }

    @Test func missingLipsMentionTheCause() {
        #expect(UnmeasuredReason.lips(issues: [.headTurned]).contains("head is turned"))
        #expect(UnmeasuredReason.lips(issues: [.underexposed]).contains("too dim"))
        #expect(UnmeasuredReason.lips(issues: []) == ScanAdvice(.lipsNotMeasurable).advice)
    }

    /// FaceScan drops skin it can't read under tinted light (very pale skin in cool light reads grey).
    /// The reason must name the light, not tell the person their face was covered.
    @Test func missingSkinNamesTheLightWhenThatsWhy() {
        let tinted = UnmeasuredReason.skin(issues: [.colorCast, .skinNotMeasurable])
        #expect(tinted.contains("tinted"))
        #expect(tinted.contains("Daylight"))
        #expect(!tinted.contains("cheeks"))
        #expect(UnmeasuredReason.skin(issues: [.underexposed]).contains("too dim"))
        #expect(UnmeasuredReason.skin(issues: [.skinNotMeasurable]) == ScanAdvice(.skinNotMeasurable).advice)
    }

    @Test func profileFailuresAlwaysExplainAndOfferARetake() {
        let noColour = ProfileWording.failure(ToneProfileError.noColor, issues: [])
        #expect(noColour.title == "Use a colour photo")
        let noSkin = ProfileWording.failure(ToneProfileError.skinNotMeasured, issues: [.colorCast])
        #expect(noSkin.message.contains("tinted"))
    }

    @Test func liveGuidanceIsPlainLanguage() {
        let all: [LiveGuidance] = [.findFace, .oneFace, .moveCloser, .moveBack, .centre, .faceCamera, .holdStill, .ready, .paused]
            + QualityIssue.allCases.map(LiveGuidance.light)
        for guidance in all {
            #expect(!guidance.text.isEmpty)
            #expect(!guidance.text.lowercased().contains("color"))
            #expect(!guidance.text.lowercased().contains("dark"))
        }
    }
}
