import FaceScan
import Testing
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

    @Test func missingEyesUseTheMostSpecificCause() {
        #expect(UnmeasuredReason.eyes(issues: [.underexposed, .headTurned]).contains("head is turned"))
        #expect(UnmeasuredReason.eyes(issues: [.faceTooSmall]).contains("small in the photo"))
        #expect(UnmeasuredReason.eyes(issues: [.eyesNotMeasurable]) == ScanAdvice(.eyesNotMeasurable).advice)
        #expect(UnmeasuredReason.eyes(issues: []) == ScanAdvice(.eyesNotMeasurable).advice)
    }

    @Test func missingLipsMentionATurnedHead() {
        #expect(UnmeasuredReason.lips(issues: [.headTurned]).contains("head is turned"))
        #expect(UnmeasuredReason.lips(issues: []) == ScanAdvice(.lipsNotMeasurable).advice)
    }

    @Test func liveGuidanceIsPlainLanguage() {
        let all: [LiveGuidance] = [.findFace, .oneFace, .moveCloser, .moveBack, .centre, .faceCamera, .holdStill, .ready]
            + QualityIssue.allCases.map(LiveGuidance.light)
        for guidance in all {
            #expect(!guidance.text.isEmpty)
            #expect(!guidance.text.lowercased().contains("color"))
            #expect(!guidance.text.lowercased().contains("dark"))
        }
    }
}
