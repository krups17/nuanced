import Foundation

/// Everything the person has told us after the scan. Pure, so it's testable and can be stored or sent.
nonisolated struct JourneyState: Equatable, Sendable {
    var depth: DepthConfirmation?
    /// `false` when they said the undertone we saw isn't them; `nil` until answered.
    var undertoneAgreed: Bool?
    var steps: ObservationSteps
    /// Ids of chosen `NuanceOption`s: touch-area answers and example chips.
    private(set) var selectedOptions: Set<String> = []
    /// Stored exactly as written. Nothing interprets it.
    var ownWords = ""

    init(observations: [Observation]) {
        steps = ObservationSteps(observations)
    }

    static let allOptions: [NuanceOption] = FaceArea.allCases.flatMap(\.options) + NuanceCatalog.chips

    static func option(id: String) -> NuanceOption? {
        allOptions.first { $0.id == id }
    }

    func isSelected(_ option: NuanceOption) -> Bool {
        selectedOptions.contains(option.id)
    }

    /// - Returns: The acknowledgement when the option was just chosen, `nil` when it was un-chosen.
    @discardableResult
    mutating func toggle(_ option: NuanceOption) -> String? {
        if selectedOptions.remove(option.id) != nil { return nil }
        selectedOptions.insert(option.id)
        return option.acknowledgement
    }

    func selectedCount(in area: FaceArea) -> Int {
        area.options.filter(isSelected).count
    }

    var trimmedOwnWords: String? {
        let text = ownWords.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Confirmed scan observations first, then answers in catalog order, one entry per distinct nuance.
    /// The same nuance told twice (seen in the scan, then tapped) is kept once, as seen in the scan.
    var nuances: [Nuance] {
        let chosen = Self.allOptions.filter(isSelected).map(\.nuance)
        var seen: Set<String> = []
        return (steps.confirmedNuances + chosen).filter { seen.insert($0.identity).inserted }
    }
}
