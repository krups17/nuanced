import FaceScan
import Testing
import ToneProfile

struct DepthTests {
    let profiler = ToneProfiler()
    var config: ToneProfileConfiguration { profiler.configuration }

    func depth(_ l: Double, hue: Double = 55, saturation: Double = 0.3) throws -> PersonalColorProfile.Depth {
        try profiler.profile(ToneProfileInput(skin: skinColor(lightness: l, hueDegrees: hue, saturation: saturation))).depth
    }

    @Test func levelsAreMonotonicAndChangeAtTheConfiguredBoundaries() throws {
        var previous: PersonalColorProfile.Depth?
        var boundaries: [Double] = []
        for step in 0...400 {
            let l = 100 - Double(step) * 0.25
            let current = try depth(l)
            if let previous {
                #expect(current.score >= previous.score && current.level >= previous.level, "L* \(l)")
                if current.level != previous.level {
                    #expect(current.level == previous.deeper, "skipped a step at L* \(l)")
                    boundaries.append(l)
                }
            }
            previous = current
        }
        #expect(boundaries.count == PersonalColorProfile.DepthLevel.allCases.count - 1)
        for (found, configured) in zip(boundaries, config.depthBoundaries) {
            #expect(found <= configured && found > configured - 0.25, "\(boundaries) vs \(config.depthBoundaries)")
        }
    }

    @Test func deepEndHasDistinctSteps() throws {
        let levels = try [45.0, 38, 31, 24].map { try depth($0).level }
        #expect(levels == [.deep, .veryDeep, .extraDeep, .ultraDeep])
    }

    @Test func scoreKeepsMovingThroughTheDeepestStep() throws {
        let scores = try [28.0, 22, 15].map { try depth($0).score }
        #expect(scores[0] < scores[1] && scores[1] < scores[2] && scores[2] < 10, "\(scores)")
        #expect(try depth(5).score == 10)
    }

    @Test func onlyTheOpenEndedLightestStepSitsAboveWherePhotosRarelyReach() throws {
        #expect(try depth(86.8).level == .veryFair)
        #expect(try depth(85).level == .fair)
    }

    @Test func neighbouringStepsAreOffered() throws {
        let lightest = try depth(95), deepest = try depth(12)
        #expect(lightest.level == .veryFair && lightest.lighter == nil && lightest.deeper == .fair)
        #expect(deepest.level == .ultraDeep && deepest.lighter == .extraDeep && deepest.deeper == nil)
        let middle = try depth(73)
        #expect(middle.level == .medium && middle.lighter == .lightMedium && middle.deeper == .mediumDeep)
    }

    @Test func depthDependsOnLightnessAlone() throws {
        // Unlike ITA, which uses b*, undertone can't shift someone's depth.
        let readings = try [(40.0, 0.2), (55, 0.3), (68, 0.38)].map { try depth(52, hue: $0.0, saturation: $0.1) }
        #expect(readings.allSatisfy { $0 == readings[0] })
    }
}
