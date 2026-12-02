import Foundation

/// Everything the person has told us after the scan. Pure, so it's testable and can be stored or sent.
nonisolated struct JourneyState: Equatable, Sendable {
    var depth: DepthConfirmation?
    /// `false` when they said the undertone we saw isn't them; `nil` until answered. Only their answer
    /// changes it, and a rescan starts from a "not me" they gave before.
    private(set) var undertoneAgreed: Bool?
    /// The "not me" is the one from before, not yet answered again in this journey.
    private(set) var undertoneSetAsideBefore = false
    var steps: NoticedSteps
    /// Ids of chosen `NuanceOption`s: touch-area answers and example chips.
    private(set) var selectedOptions: Set<String> = []
    /// Stored exactly as written. Nothing interprets it. A rescan starts with the words they saved.
    var ownWords = ""
    /// `ownWords` began as the words saved in their profile, so it's their edited version of them.
    let editsSavedWords: Bool

    /// - Parameter profile: Their saved profile when this is a rescan.
    init(noticed: [NoticedItem], continuing profile: PersonalProfile? = nil) {
        steps = NoticedSteps(noticed)
        ownWords = profile?.ownWords ?? ""
        editsSavedWords = profile?.ownWords != nil
        if profile?.undertoneAgreed == false {
            undertoneAgreed = false
            undertoneSetAsideBefore = true
        }
    }

    mutating func answerUndertone(agreed: Bool) {
        undertoneAgreed = agreed
        undertoneSetAsideBefore = false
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

    /// Confirmed scan items first, then answers in catalog order, one entry per distinct nuance.
    /// The same nuance told twice (seen in the scan, then tapped) is kept once, as seen in the scan.
    var nuances: [Nuance] {
        let chosen = Self.allOptions.filter(isSelected).map(\.nuance)
        var seen: Set<String> = []
        return (steps.confirmedNuances + chosen).filter { seen.insert($0.identity).inserted }
    }
}
