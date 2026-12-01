import CoreGraphics
import FaceScan
import Foundation
import Testing

/// Uses only the public API (no `@testable`), as the app will for previews.
@Suite struct PublicAPITests {
    @Test func resultCanBeBuiltForPreviews() throws {
        func reading(_ hex: String) -> ColorReading {
            let lab = LabColor(hex: hex)!
            return ColorReading(lab: lab, hex: lab.hex, sampleCount: 100, spread: 2)
        }
        let upper = reading("#7A4A42"), lower = reading("#B4645E")
        let result = FaceScanResult(
            imageWidth: 300, imageHeight: 400,
            face: FaceGeometry(interPupilDistance: 120, rollDegrees: 0, yawDegrees: 0, pitchDegrees: nil),
            skin: SkinReading(combined: reading("#8D6149"), regions: [
                SkinRegionReading(region: .leftCheek, reading: reading("#8D6149"), isIncluded: true),
            ]),
            lips: LipReading(
                upper: upper, lower: lower,
                difference: LipDifference(upper: upper.lab, lower: lower.lab),
                isTwoTone: LipReading.isTwoTone(upper: upper.lab, lower: lower.lab)
            ),
            eyes: EyeReading(iris: reading("#3A2523"), left: nil, right: reading("#3A2523")),
            hair: HairReading(color: reading("#141110"), source: .estimate),
            eyeWhite: reading("#CAC9BF"),
            issues: [],
            regions: [ScanRegion(kind: .leftCheek, outline: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 1), CGPoint(x: 5, y: 9)])]
        )
        #expect(result.lips?.isTwoTone == true)
        let decoded = try JSONDecoder().decode(FaceScanResult.self, from: JSONEncoder().encode(result))
        #expect(decoded == result)
    }
}
