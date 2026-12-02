/// The twelve seasonal palettes. Each is a point on three axes (temperature, value and chroma) whose
/// values live in the season data file (`SeasonData`), not here.
public enum Season: String, Codable, CaseIterable, Sendable {
    case lightSpring, warmSpring, brightSpring
    case lightSummer, coolSummer, softSummer
    case softAutumn, warmAutumn, deepAutumn
    case deepWinter, coolWinter, brightWinter

    /// As the app shows it, e.g. "Soft Autumn".
    public var name: String {
        switch self {
        case .lightSpring: "Light Spring"
        case .warmSpring: "Warm Spring"
        case .brightSpring: "Bright Spring"
        case .lightSummer: "Light Summer"
        case .coolSummer: "Cool Summer"
        case .softSummer: "Soft Summer"
        case .softAutumn: "Soft Autumn"
        case .warmAutumn: "Warm Autumn"
        case .deepAutumn: "Deep Autumn"
        case .deepWinter: "Deep Winter"
        case .coolWinter: "Cool Winter"
        case .brightWinter: "Bright Winter"
        }
    }

    public var family: SeasonFamily {
        switch self {
        case .lightSpring, .warmSpring, .brightSpring: .spring
        case .lightSummer, .coolSummer, .softSummer: .summer
        case .softAutumn, .warmAutumn, .deepAutumn: .autumn
        case .deepWinter, .coolWinter, .brightWinter: .winter
        }
    }
}

public enum SeasonFamily: String, Codable, CaseIterable, Sendable {
    case spring, summer, autumn, winter
}

/// Which season is the person's, and why.
public struct SeasonVerdict: Codable, Sendable, Equatable {
    public let season: Season
    /// A close second, or `nil` when no other season is close. After a face-off it's the other season
    /// in it. Otherwise it's the next nearest season when it's within the margin that would call for a
    /// face-off (`SeasonDecision.faceOffBelowMargin`) and isn't tied with another season.
    public let runnerUp: Season?
    /// 0...1: how clearly this season beats the runner-up, and how much of it the person's own choices
    /// settled. A photo-only estimate is capped (`SeasonDecision.photoOnlyConfidenceCap`).
    public let confidence: Double
    /// Plain sentences, most important first. Where the person's choices contradict the photo, says so.
    public let reasons: [String]
    public let basis: SeasonBasis

    public init(season: Season, runnerUp: Season?, confidence: Double, reasons: [String], basis: SeasonBasis) {
        self.season = season
        self.runnerUp = runnerUp
        self.confidence = confidence
        self.reasons = reasons
        self.basis = basis
    }
}

public enum SeasonBasis: String, Codable, CaseIterable, Sendable {
    /// The person's own choices set all three axes (warm or cool, light or deep, soft or bright).
    case yourChoices
    /// No axis was chosen (every round skipped or not yet shown): the photo's reading only.
    case photoEstimate
    /// Some axes from the person's choices, the rest from the photo.
    case both
}
