import FaceScan
import Foundation
import ToneProfile

/// Everything the app keeps about the person, on this phone only.
///
/// Versioned and tolerant: every field but the identity decodes with a default, so an older (or
/// newer) file still loads, and a change in ToneProfile's format loses the colour profile reading at
/// worst, never the person's profile.
nonisolated struct PersonalProfile: Codable, Equatable, Sendable {
    static let currentVersion = 1
    /// Older scans kept for "my scans"; the latest is separate.
    static let historyLimit = 12

    var version = Self.currentVersion
    /// Stable across devices once profiles sync.
    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var nickname = ""
    /// The face photo is stored only while this is on.
    var keepsPhoto = false
    var appearance = ProfileAppearance()
    var latest: ScanRecord
    /// Newest first, at most `historyLimit`.
    var history: [ScanRecord] = []
    var confirmedDepth: DepthConfirmation?
    var undertoneAgreed: Bool?
    var nuances: [SavedNuance] = []
    /// Kept exactly as written; never interpreted.
    var ownWords: String?
    /// Their season and palette from draping: the headline. `nil` until they've draped.
    var colourAnalysis: ColourAnalysisRecord?

    init(id: UUID = UUID(), now: Date, scan: ScanRecord) {
        self.id = id
        createdAt = now
        updatedAt = now
        latest = scan
    }

    /// What VoiceOver and the header call them; "My profile" until they choose a name.
    var displayName: String {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "My profile" : name
    }

    /// Up to two initials for the avatar when no photo is kept.
    var initials: String {
        let words = nickname.split(whereSeparator: \.isWhitespace).prefix(2)
        let letters = words.compactMap(\.first).map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "♡" : letters
    }

    /// The depth to use: theirs once confirmed, otherwise the latest scan's estimate.
    var depth: PersonalColorProfile.DepthLevel? {
        confirmedDepth?.level ?? latest.colourProfile?.depth.level
    }

    enum CodingKeys: String, CodingKey {
        case version, id, createdAt, updatedAt, nickname, keepsPhoto, appearance, latest, history
        case confirmedDepth, undertoneAgreed, nuances, ownWords, colourAnalysis
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 0
        id = try c.decode(UUID.self, forKey: .id)
        latest = try c.decode(ScanRecord.self, forKey: .latest)
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? latest.date
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? latest.date
        nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        keepsPhoto = (try? c.decode(Bool.self, forKey: .keepsPhoto)) ?? false
        appearance = (try? c.decode(ProfileAppearance.self, forKey: .appearance)) ?? ProfileAppearance()
        history = (try? c.decode([ScanRecord].self, forKey: .history)) ?? []
        confirmedDepth = try? c.decode(DepthConfirmation.self, forKey: .confirmedDepth)
        undertoneAgreed = try? c.decode(Bool.self, forKey: .undertoneAgreed)
        nuances = (try? c.decode([SavedNuance].self, forKey: .nuances)) ?? []
        ownWords = try? c.decode(String.self, forKey: .ownWords)
        colourAnalysis = try? c.decode(ColourAnalysisRecord.self, forKey: .colourAnalysis)
    }
}

/// One scan's measurements. Names and hex codes are derived when shown, so better naming reaches old
/// scans too.
nonisolated struct ScanRecord: Codable, Equatable, Sendable {
    var date: Date
    var skin: LabColor?
    var upperLip: LabColor?
    var lowerLip: LabColor?
    var eyes: LabColor?
    var hair: LabColor?
    /// Depth, undertone family, redness, chroma, contrast, lips, confidence and caveats.
    var colourProfile: PersonalColorProfile?

    init(date: Date, result: FaceScanResult, colourProfile: PersonalColorProfile?) {
        self.date = date
        skin = result.skin?.combined.lab
        upperLip = result.lips?.upper.lab
        lowerLip = result.lips?.lower.lab
        eyes = result.eyes?.iris.lab
        hair = result.hair?.color.lab
        self.colourProfile = colourProfile
    }

    enum CodingKeys: String, CodingKey {
        case date, skin, upperLip, lowerLip, eyes, hair, colourProfile
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(Date.self, forKey: .date)
        skin = try? c.decode(LabColor.self, forKey: .skin)
        upperLip = try? c.decode(LabColor.self, forKey: .upperLip)
        lowerLip = try? c.decode(LabColor.self, forKey: .lowerLip)
        eyes = try? c.decode(LabColor.self, forKey: .eyes)
        hair = try? c.decode(LabColor.self, forKey: .hair)
        colourProfile = try? c.decode(PersonalColorProfile.self, forKey: .colourProfile)
    }
}

/// A nuance as kept in the profile: removable on its own, and dated so "new" can be shown.
nonisolated struct SavedNuance: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var nuance: Nuance
    var addedAt: Date
}

/// What a finished journey adds to the profile.
nonisolated struct JourneyAnswers: Equatable, Sendable {
    var scan: ScanRecord
    var depth: DepthConfirmation?
    var undertoneAgreed: Bool?
    var nuances: [Nuance]
    var ownWords: String?
    /// When this journey included draping.
    var colourAnalysis: ColourAnalysisRecord? = nil
    /// `ownWords` is their edit of the saved words (a rescan starts with them in the field), so it
    /// replaces them, even when empty. Otherwise new words go after any saved ones, never replacing words
    /// they weren't shown.
    var replacesOwnWords = false
}

nonisolated extension PersonalProfile {
    /// A new profile from a first journey.
    static func create(from answers: JourneyAnswers, nickname: String, keepsPhoto: Bool, now: Date) -> PersonalProfile {
        var profile = PersonalProfile(now: now, scan: answers.scan)
        profile.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.keepsPhoto = keepsPhoto
        profile.confirmedDepth = answers.depth
        profile.undertoneAgreed = answers.undertoneAgreed
        profile.nuances = answers.nuances.map { SavedNuance(nuance: $0, addedAt: now) }
        profile.ownWords = answers.ownWords
        profile.colourAnalysis = answers.colourAnalysis
        return profile
    }

    /// A rescan: new measurements, older ones into history; their confirmed choices and nuances stay
    /// unless the new journey changes them. A newly confirmed depth that differs from the one they
    /// already confirmed is not applied here: it comes back as a conflict to ask about.
    /// - Returns: The updated profile, and the depth to ask about replacing, if any.
    func updated(with answers: JourneyAnswers, now: Date) -> (PersonalProfile, depthToAskAbout: DepthConfirmation?) {
        var profile = self
        profile.history.insert(latest, at: 0)
        profile.history = Array(profile.history.prefix(Self.historyLimit))
        profile.latest = answers.scan
        profile.updatedAt = now

        var conflict: DepthConfirmation?
        if let new = answers.depth {
            if let old = confirmedDepth, old.level != new.level {
                conflict = new
            } else {
                profile.confirmedDepth = new
            }
        }
        if let agreed = answers.undertoneAgreed { profile.undertoneAgreed = agreed }

        let known = Set(nuances.map(\.nuance.identity))
        profile.nuances += answers.nuances.filter { !known.contains($0.identity) }.map { SavedNuance(nuance: $0, addedAt: now) }
        let words = answers.ownWords?.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = words?.isEmpty == false ? words : nil
        if answers.replacesOwnWords {
            profile.ownWords = written
        } else if let written {
            profile.ownWords = ownWords.map { "\($0)\n\n\(written)" } ?? written
        }
        // Their season changes only when they drape again.
        if let analysis = answers.colourAnalysis { profile.colourAnalysis = analysis }
        return (profile, conflict)
    }

    /// Their answer to "replace your confirmed depth?".
    mutating func resolveDepth(_ new: DepthConfirmation, replace: Bool) {
        if replace { confirmedDepth = new }
    }

    mutating func removeNuance(id: SavedNuance.ID) {
        nuances.removeAll { $0.id == id }
    }

    /// Adds a nuance unless it's already there. - Returns: Whether it was added.
    @discardableResult
    mutating func addNuance(_ nuance: Nuance, now: Date) -> Bool {
        guard !nuances.contains(where: { $0.nuance.identity == nuance.identity }) else { return false }
        nuances.append(SavedNuance(nuance: nuance, addedAt: now))
        return true
    }

    /// Every option the edit screen offers.
    static var editableOptions: [NuanceOption] { JourneyState.allOptions }

    /// Applies the edit screen: removes what was switched off, adds what was switched on (as told by
    /// them), and keeps their own words as written; empty clears them.
    mutating func applyNuanceEdits(selected: Set<String>, ownWords: String, now: Date) {
        nuances.removeAll { !selected.contains($0.nuance.identity) }
        for option in Self.editableOptions where selected.contains(option.nuance.identity) {
            addNuance(option.nuance, now: now)
        }
        let words = ownWords.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ownWords = words.isEmpty ? nil : words
    }

    /// What's new since the previous scan, for the "new" touches on the profile.
    var changes: ProfileChanges {
        ProfileChanges(latest: latest, previous: history.first, nuances: nuances, since: history.first?.date)
    }
}

/// Differences worth marking "new": colours that visibly moved since the last scan, and nuances
/// added since it.
nonisolated struct ProfileChanges: Equatable, Sendable {
    /// ΔE*ab above this is a change you could see side by side.
    static let visibleDifference = 3.0

    enum Colour: String, CaseIterable, Sendable {
        case skin, upperLip, lowerLip, eyes, hair
    }

    let changedColours: Set<Colour>
    let newNuances: Set<SavedNuance.ID>

    init(latest: ScanRecord, previous: ScanRecord?, nuances: [SavedNuance], since: Date?) {
        guard let previous, let since else {
            changedColours = []
            newNuances = []
            return
        }
        func moved(_ a: LabColor?, _ b: LabColor?) -> Bool {
            guard let a, let b else { return (a == nil) != (b == nil) }
            return a.distance(to: b) > Self.visibleDifference
        }
        var changed: Set<Colour> = []
        if moved(latest.skin, previous.skin) { changed.insert(.skin) }
        if moved(latest.upperLip, previous.upperLip) { changed.insert(.upperLip) }
        if moved(latest.lowerLip, previous.lowerLip) { changed.insert(.lowerLip) }
        if moved(latest.eyes, previous.eyes) { changed.insert(.eyes) }
        if moved(latest.hair, previous.hair) { changed.insert(.hair) }
        changedColours = changed
        newNuances = Set(nuances.filter { $0.addedAt > since }.map(\.id))
    }
}
