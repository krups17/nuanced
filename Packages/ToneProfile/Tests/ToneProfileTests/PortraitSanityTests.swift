import CoreGraphics
import FaceScan
import Foundation
import ImageIO
import Testing
import ToneProfile

/// Runs FaceScan's six portrait fixtures (read in place; see FaceScan's Fixtures/SOURCES.md) through the
/// scanner and the profiler and prints the profiles, with a calibration report comparing each depth step to
/// the SOURCES.md words (one person's visual judgement, not asserted). Real people, so the only assertions
/// are that portrait 1 is the deepest and portrait 6 the lightest, at least two steps apart, and that a
/// flagged colour cast is reported. Serialized because concurrent scans inside tasks can deadlock in Vision
/// (see `FaceScanner`).
@Suite(.serialized) struct PortraitSanityTests {
    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ToneProfileTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // ToneProfile
        .deletingLastPathComponent()  // Packages
        .appending(path: "FaceScan/Tests/FaceScanTests/Fixtures")

    /// From SOURCES.md: deep (1), medium-deep (2, 3), medium (4, 5), fair (6).
    static let describedDepth: [Int: PersonalColorProfile.DepthLevel] = [
        1: .deep, 2: .mediumDeep, 3: .mediumDeep, 4: .medium, 5: .medium, 6: .fair,
    ]

    static func image(_ number: Int) throws -> CGImage {
        let url = fixtures.appending(path: "portrait-\(number).jpg")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "missing fixture \(url.path)")
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test func sixPortraits() async throws {
        let profiler = ToneProfiler()
        var profiles: [Int: PersonalColorProfile] = [:]
        for number in 1...6 {
            let scan = try await FaceScanner().scan(Self.image(number))
            let p = try profiler.profile(scan)
            profiles[number] = p
            print(Self.describe(number, p))

            if scan.issues.contains(.colorCast) {
                #expect(p.caveats.contains(.colorCast) && p.confidence.color.level == .low, "portrait-\(number)")
            }
        }

        print("Depth calibration report (SOURCES.md word vs step):")
        for number in 1...6 {
            let level = try #require(profiles[number]).depth.level, described = try #require(Self.describedDepth[number])
            print("  portrait-\(number): \(described.name) vs \(level.name), \(level.index - described.index) step(s)")
        }

        let deepest = try #require(profiles[1]), lightest = try #require(profiles[6])
        for (number, p) in profiles where number != 1 && number != 6 {
            #expect(deepest.depth.score > p.depth.score && lightest.depth.score < p.depth.score, "portrait-\(number)")
        }
        #expect(deepest.depth.level.index - lightest.depth.level.index >= 2)
    }

    static func describe(_ number: Int, _ p: PersonalColorProfile) -> String {
        func f(_ v: Double) -> String { String(format: "%.2f", v) }
        var lines = [
            "portrait-\(number): \(p.summary)",
            "  depth L* \(f(p.depth.lightness)) score \(f(p.depth.score)) \(p.depth.level.name)"
                + " | family \(p.undertone.family.name), hue reading \(f(p.undertone.hueScore)) \(p.undertone.hueLabel.name)"
                + " (hue \(f(p.undertone.hueDegrees))°, typical \(f(p.undertone.typicalHueDegrees))°)"
                + " | redness \(f(p.redness.score)) \(p.redness.label.name), olive lean \(p.oliveLean.rawValue)"
                + " | chroma \(f(p.chroma.score)) \(p.chroma.label.name)",
        ]
        if let c = p.contrast {
            lines.append("  contrast \(f(c.ratio)) \(c.level.rawValue) (hair \(c.skinToHair.map(f) ?? "-"), eyes \(c.skinToEyes.map(f) ?? "-"))")
        }
        if let l = p.lips {
            lines.append("  lips: \(l.depth.name) (\(f(l.depthRatio))), \(l.color.name) (\(f(l.hueShift))°), two-tone \(l.isTwoTone)")
        }
        lines.append("  confidence depth \(f(p.confidence.depth.value)) colour \(f(p.confidence.color.value))"
            + " photo quality \(p.confidence.photoQuality.level.rawValue) | caveats: \(p.caveats.map(\.rawValue).joined(separator: ", "))")
        return lines.joined(separator: "\n")
    }
}

extension PersonalColorProfile.DepthLevel {
    var index: Int { Self.allCases.firstIndex(of: self) ?? -1 }
}
