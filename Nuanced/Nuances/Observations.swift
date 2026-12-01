import FaceScan
import ToneProfile

/// One thing the scan really measured, said back to the person to confirm.
nonisolated struct Observation: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case twoToneLips
        case contrast
        case foreheadDeeper
        case foreheadLighter
    }

    let id: Kind
    let headline: String
    let sentence: String
    /// Areas softly highlighted on the photo while this is shown.
    let regions: [RegionKind]
    /// Recorded when the person says "That's me"; `nil` when it informs the profile instead.
    let nuance: Nuance?
    let acknowledgement: String
}

nonisolated enum Observations {
    /// Forehead and both cheeks must differ by at least this much L* before a difference is mentioned.
    /// Provisional: big enough to see, small enough that most even lighting doesn't trigger it.
    static let regionDifferenceThreshold = 4.0

    static let declined = "Thanks. We won't count it."

    /// Only what the engine measures: two-tone lips, contrast, and forehead against both cheeks. Nothing
    /// here is guessed, and texture is never claimed.
    static func make(result: FaceScanResult, profile: PersonalColorProfile?) -> [Observation] {
        var observations: [Observation] = []

        if result.lips?.isTwoTone == true {
            observations.append(Observation(
                id: .twoToneLips,
                headline: "Two-tone lips",
                sentence: "Your top lip is a deeper, browner shade than your bottom lip. That's natural and common, and it changes how lip colours show on you.",
                regions: [.upperLip, .lowerLip],
                nuance: Nuance(kind: .twoToneLips, area: .lips, source: .scan),
                acknowledgement: Acknowledgement.flags("sheer lip colours that let both tones show")
            ))
        }

        if let profile, let contrast = profile.contrast, profile.confidence.contrast?.level != .low,
           contrast.level != .medium {
            let features = switch (contrast.skinToHair, contrast.skinToEyes) {
            case (.some, .some): "hair and eyes"
            case (.some, nil): "hair"
            default: "eyes"
            }
            let regions: [RegionKind] = (contrast.skinToEyes != nil ? [.leftIris, .rightIris] : [])
                + (contrast.skinToHair != nil ? [.hair] : [])
            observations.append(contrast.level == .high
                ? Observation(
                    id: .contrast,
                    headline: "High contrast",
                    sentence: "Your \(features) stand out strongly against your skin. That's high contrast, and bold colour has a lot to work with.",
                    regions: regions, nuance: nil,
                    acknowledgement: "Noted. Contrast is one input for your colours, never a rule."
                )
                : Observation(
                    id: .contrast,
                    headline: "Low contrast",
                    sentence: "Your skin and \(features) are close in depth. That's low contrast, which we treat as one input, never a reason to avoid bold colour.",
                    regions: regions, nuance: nil,
                    acknowledgement: "Noted. Contrast is one input for your colours, never a rule."
                ))
        }

        if let difference = foreheadDifference(result) {
            let deeper = difference > 0
            observations.append(Observation(
                id: deeper ? .foreheadDeeper : .foreheadLighter,
                headline: deeper ? "A deeper forehead" : "A lighter forehead",
                sentence: "In this photo your forehead reads a little \(deeper ? "deeper" : "lighter") than your cheeks. Many faces have more than one tone, though light can play a part too.",
                regions: [.forehead, .leftCheek, .rightCheek],
                nuance: Nuance(kind: .unevenTone, area: deeper ? .forehead : .overall, source: .scan),
                acknowledgement: Acknowledgement.kept
            ))
        }
        return observations
    }

    /// Cheeks L* minus forehead L* when the forehead is deeper (positive) or lighter (negative) than *both*
    /// cheeks by the threshold. Comparing against both keeps light falling on one side from counting, and
    /// regions the engine left out (hair, a beard, glasses) are never used.
    static func foreheadDifference(_ result: FaceScanResult) -> Double? {
        func lightness(_ kind: RegionKind) -> Double? {
            result.skin?.regions.first { $0.region == kind && $0.isIncluded }?.reading?.lab.l
        }
        guard let forehead = lightness(.forehead), let left = lightness(.leftCheek), let right = lightness(.rightCheek) else {
            return nil
        }
        if forehead <= min(left, right) - regionDifferenceThreshold { return min(left, right) - forehead }
        if forehead >= max(left, right) + regionDifferenceThreshold { return max(left, right) - forehead }
        return nil
    }
}

/// Showing observations one at a time and recording each answer.
nonisolated struct ObservationSteps: Equatable, Sendable {
    let observations: [Observation]
    private(set) var index = 0
    private(set) var answers: [Observation.Kind: Bool] = [:]

    init(_ observations: [Observation]) {
        self.observations = observations
    }

    var current: Observation? { observations.indices.contains(index) ? observations[index] : nil }
    var isFinished: Bool { current == nil }
    /// "1 of 3".
    var position: String { "\(min(index + 1, observations.count)) of \(observations.count)" }

    /// - Returns: The line to show back to the person, or `nil` once everything is answered.
    @discardableResult
    mutating func answer(agrees: Bool) -> String? {
        guard let current else { return nil }
        answers[current.id] = agrees
        index += 1
        return agrees ? current.acknowledgement : Observations.declined
    }

    mutating func skipRest() {
        index = observations.count
    }

    /// Nuances from the observations the person agreed with.
    var confirmedNuances: [Nuance] {
        observations.filter { answers[$0.id] == true }.compactMap(\.nuance)
    }
}
