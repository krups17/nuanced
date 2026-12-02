import Recs
import ToneProfile

// The one place the app's profile becomes what the Recs matcher reads.

extension Recs.Nuance {
    /// The app's nuance types mirror Recs's value for value, so this maps by raw value and loses nothing,
    /// including kinds and areas either side doesn't know yet.
    nonisolated init(_ nuance: Nuanced.Nuance) {
        self.init(
            kind: Recs.NuanceKind(rawValue: nuance.kind.rawValue),
            area: nuance.area.map { Recs.NuanceArea(rawValue: $0.rawValue) },
            severity: nuance.severity.flatMap { Recs.NuanceSeverity(rawValue: $0.rawValue) },
            source: nuance.source == .scan ? .scan : .user,
            detail: nuance.detail
        )
    }
}

extension Nuanced.Nuance {
    /// For showing a nuance the matcher returns in the profile's own words.
    nonisolated init(_ nuance: Recs.Nuance) {
        self.init(
            kind: Nuanced.NuanceKind(rawValue: nuance.kind.rawValue),
            area: nuance.area.map { Nuanced.NuanceArea(rawValue: $0.rawValue) },
            severity: nuance.severity.flatMap { Nuanced.NuanceSeverity(rawValue: $0.rawValue) },
            source: nuance.source == .scan ? .scan : .user,
            detail: nuance.detail
        )
    }
}

extension MatchProfile {
    /// The person as the matcher sees them: the latest scan's colour profile, the depth they confirmed and
    /// the nuances saved in their profile. `nil` when the latest scan has no colour profile (skin not
    /// measured, a black-and-white photo), since there's nothing to match against.
    nonisolated init?(_ profile: PersonalProfile) {
        guard let colourProfile = profile.latest.colourProfile else { return nil }
        let nuances = profile.nuances.map { Recs.Nuance($0.nuance) }
        self.init(profile: colourProfile, confirmedDepth: profile.confirmedDepth?.level, nuances: nuances)
        // Recs adds two-tone lips whenever the scan saw them; the saved list is what the person kept, and a
        // declined one is promised not to count.
        if !nuances.contains(where: { $0.kind == .twoToneLips }) {
            self.nuances.removeAll { $0.kind == .twoToneLips }
        }
        // They said the photo's undertone isn't theirs, so only depth is compared.
        if profile.undertoneAgreed == false { undertone = nil }
    }
}
