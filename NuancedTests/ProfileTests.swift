import CoreGraphics
import FaceScan
import Foundation
import SwiftUI
import Testing
import ToneProfile
import UIKit
@testable import Nuanced

/// A store in its own temporary folder, removed by the caller. The space in the name is like the
/// real "Application Support": paths with spaces once made the store miss its own files.
private func temporaryStore() -> ProfileStore {
    ProfileStore(directory: FileManager.default.temporaryDirectory.appending(path: "Profile Tests \(UUID().uuidString)"))
}

/// Read through a new URL, so the answer comes from the disk and not from a cached value.
private func isExcludedFromBackup(_ url: URL) throws -> Bool {
    try URL(filePath: url.path(percentEncoded: false)).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
}

private let day: TimeInterval = 24 * 3600
private let start = Date(timeIntervalSince1970: 1_790_000_000)

private func record(_ sample: String = "portrait-1", date: Date = start, _ edit: (inout [String: Any]) -> Void = { _ in }) throws -> ScanRecord {
    let result = try Samples.result(sample, edit)
    return ScanRecord(date: date, result: result, colourProfile: try? ToneProfiler().profile(result))
}

private func answers(
    _ scan: ScanRecord, depth: DepthConfirmation? = nil, nuances: [Nuance] = [], ownWords: String? = nil
) -> JourneyAnswers {
    JourneyAnswers(scan: scan, depth: depth, undertoneAgreed: nil, nuances: nuances, ownWords: ownWords)
}

private let dryLips = Nuance(kind: .dryness, area: .lips, source: .user)
private let twoTone = Nuance(kind: .twoToneLips, area: .lips, source: .scan)
private let blush = Nuance(kind: .other, source: .user, detail: "Blush disappears on me")

struct ProfileStoreTests {
    @Test func roundTripsEverything() throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        var profile = PersonalProfile.create(
            from: answers(try record(), depth: DepthConfirmation(choice: .deeper, level: .deep), nuances: [dryLips, blush], ownWords: "Ashy shades"),
            nickname: "  Sam  ", keepsPhoto: false, now: start
        )
        profile.appearance = ProfileAppearance(theme: .mint, sticker: .moon)
        profile.undertoneAgreed = false
        profile.colourAnalysis = ColourAnalysisRecord(
            date: start, seasonName: "Soft Autumn", season: "softAutumn", runnerUpName: "Warm Autumn", metalName: "Gold",
            palette: [PaletteSwatch(name: "sage", hex: "#8F9E7E", role: .main)], choicesJSON: Data("[]".utf8)
        )
        try store.save(profile)

        let loaded = try #require(try store.load())
        #expect(loaded == profile)
        #expect(loaded.nickname == "Sam")
        #expect(loaded.latest.colourProfile != nil)
    }

    @Test func noProfileLoadsAsNil() throws {
        let store = temporaryStore()
        #expect(try store.load() == nil)
        #expect(!store.hasProfile)
    }

    @Test func photoIsWrittenOnlyWhenKept() throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let photo = Data([0xFF, 0xD8, 0xFF])
        var profile = PersonalProfile.create(from: answers(try record()), nickname: "", keepsPhoto: false, now: start)

        try store.save(profile, photo: photo)
        #expect(!FileManager.default.fileExists(atPath: store.photoURL.path(percentEncoded: false)))

        profile.keepsPhoto = true
        try store.save(profile, photo: photo)
        #expect(store.loadPhoto() == photo)

        // Saving without new photo data keeps the one already there.
        try store.save(profile)
        #expect(store.loadPhoto() == photo)

        profile.keepsPhoto = false
        try store.save(profile)
        #expect(!FileManager.default.fileExists(atPath: store.photoURL.path(percentEncoded: false)))
    }

    @Test func deleteEverythingRemovesProfileAndPhoto() throws {
        let store = temporaryStore()
        let profile = PersonalProfile.create(from: answers(try record()), nickname: "", keepsPhoto: true, now: start)
        try store.save(profile, photo: Data([1, 2, 3]))
        try FileManager.default.copyItem(at: store.profileURL, to: store.unreadableURL)

        try store.deleteEverything()
        #expect(!FileManager.default.fileExists(atPath: store.directory.path(percentEncoded: false)))
        #expect(try store.load() == nil)
        #expect(store.loadPhoto() == nil)
        // Deleting again is fine.
        try store.deleteEverything()
    }

    /// The profile and photo stay on this phone: their folder is left out of iCloud and computer backups,
    /// again after "Delete everything" removes the folder and a new profile is saved.
    @Test func profileFolderIsLeftOutOfBackups() throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        var profile = PersonalProfile.create(from: answers(try record()), nickname: "", keepsPhoto: true, now: start)
        try store.save(profile, photo: Data([0xFF, 0xD8, 0xFF]))
        #expect(try isExcludedFromBackup(store.directory))

        try store.deleteEverything()
        profile.keepsPhoto = false
        try store.save(profile)
        #expect(try isExcludedFromBackup(store.directory))
    }

    @Test func unreadableProfileIsSetAsideNotOverwritten() throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.profileURL)
        #expect(throws: (any Error).self) { try store.load() }

        try store.setAsideUnreadable()
        #expect(!store.hasProfile)
        #expect(try Data(contentsOf: store.unreadableURL) == Data("not json".utf8))
    }
}

struct ProfileVersionTests {
    private func decode(_ json: String) throws -> PersonalProfile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PersonalProfile.self, from: Data(json.utf8))
    }

    @Test func minimalFileLoadsWithDefaults() throws {
        let profile = try decode("""
        {"id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "latest": {"date": "2026-11-01T10:00:00Z"}}
        """)
        #expect(profile.version == 0)
        #expect(profile.nickname.isEmpty)
        #expect(profile.displayName == "My profile")
        #expect(profile.initials == "♡")
        #expect(!profile.keepsPhoto)
        #expect(profile.appearance == ProfileAppearance())
        #expect(profile.history.isEmpty && profile.nuances.isEmpty)
        #expect(profile.confirmedDepth == nil && profile.ownWords == nil)
        #expect(profile.createdAt == profile.latest.date)
        #expect(profile.latest.skin == nil && profile.latest.colourProfile == nil)
    }

    @Test func unknownAndBrokenValuesFallBack() throws {
        let profile = try decode("""
        {"id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "version": 7, "nickname": "Ada Lovelace",
         "appearance": {"theme": "neonGreen", "sticker": "rocket", "font": "new"},
         "latest": {"date": "2026-11-01T10:00:00Z", "skin": {"l": 40, "a": 12, "b": 18},
                    "colourProfile": {"from": "a newer ToneProfile"}},
         "confirmedDepth": "deep", "keepsPhoto": "yes", "somethingNew": [1, 2, 3]}
        """)
        #expect(profile.version == 7)
        #expect(profile.initials == "AL")
        #expect(profile.appearance == ProfileAppearance(theme: .blush, sticker: .sparkles))
        #expect(profile.latest.skin == LabColor(l: 40, a: 12, b: 18))
        #expect(profile.latest.colourProfile == nil)
        #expect(profile.confirmedDepth == nil)
        #expect(!profile.keepsPhoto)
    }

    @Test func missingIdentityFails() {
        #expect(throws: (any Error).self) {
            try decode(#"{"latest": {"date": "2026-11-01T10:00:00Z"}}"#)
        }
    }

    @Test func seasonIsKeptAndToleratesChanges() throws {
        let profile = try decode("""
        {"id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "latest": {"date": "2026-11-01T10:00:00Z"},
         "colourAnalysis": {"date": "2026-11-02T10:00:00Z", "seasonName": "Soft Autumn", "season": 12,
           "palette": [{"name": "sage", "hex": "#8F9E7E", "role": "main"},
                       {"name": "new kind", "hex": "#FFFFFF", "role": "sparkle"},
                       {"hex": "#000000", "role": "main"}],
           "paletteJSON": "eyJoZWFkbGluZSI6InNvZnQifQ==", "futureField": true}}
        """)
        let analysis = try #require(profile.colourAnalysis)
        #expect(analysis.seasonName == "Soft Autumn")
        #expect(analysis.season == nil)
        #expect(analysis.palette == [PaletteSwatch(name: "sage", hex: "#8F9E7E", role: .main)])
        #expect(analysis.paletteJSON == Data(#"{"headline":"soft"}"#.utf8))

        let broken = try decode("""
        {"id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "latest": {"date": "2026-11-01T10:00:00Z"},
         "colourAnalysis": {"palette": []}}
        """)
        #expect(broken.colourAnalysis == nil)
    }

    @Test func drapingResultBecomesTheStoredSeason() throws {
        func swatch(_ id: String, _ hex: String) -> DrapeSwatch {
            DrapeSwatch(id: id, name: id, hex: hex, lab: LabColor(hex: hex) ?? LabColor(l: 50, a: 0, b: 0), family: "warm")
        }
        let palette = DrapedPalette(
            season: .softAutumn, tagline: "Warm and muted.", headline: "Soft Autumn",
            neutrals: [swatch("camel", "#B08A63")], mainColors: [swatch("sage", "#8F9E7E")],
            accents: [swatch("olive", "#6F6B3E")], avoid: [swatch("icy pink", "#F2C6DA")],
            bestMetal: swatch("gold", "#C9A54C"), metalNote: "", lipFamilies: [swatch("rosewood", "#9A5A55")],
            blushFamilies: [swatch("peach", "#D99A7E")]
        )
        let result = DrapingResult(
            verdict: SeasonResult(season: .softAutumn, runnerUp: .warmAutumn, confidence: 0.8, reasons: [], basis: .yourChoices),
            palette: palette, choices: [DrapingChoice(roundID: "r1", chosenColorID: "sage")]
        )
        let record = ColourAnalysisRecord(result, date: start)
        #expect(record.seasonName == "Soft Autumn" && record.season == "softAutumn")
        #expect(record.runnerUpName == "Warm Autumn" && record.metalName == "Gold")
        #expect(record.basis == .yourChoices)
        #expect(record.palette.map(\.role) == [.main, .neutral, .accent, .lip, .blush, .metal, .avoid])
        #expect(record.palette.allSatisfy { !$0.name.isEmpty && $0.hex.hasPrefix("#") })
        // The draping's own values come back whole.
        let choicesJSON = try #require(record.choicesJSON)
        #expect(try JSONDecoder().decode([DrapingChoice].self, from: choicesJSON) == result.choices)
        let paletteJSON = try #require(record.paletteJSON)
        #expect(try JSONDecoder().decode(DrapedPalette.self, from: paletteJSON) == palette)
    }

    /// The stored season keeps what it rests on, so the profile never shows the photo's estimate as if
    /// it came from their drapes.
    @Test func theStoredSeasonKeepsWhatItRestsOn() throws {
        let swatch = DrapeSwatch(id: "sage", name: "sage", hex: "#8F9E7E", lab: LabColor(l: 63, a: -8, b: 11), family: "soft")
        let palette = DrapedPalette(
            season: .deepWinter, tagline: "", headline: "", neutrals: [], mainColors: [swatch], accents: [], avoid: [],
            bestMetal: swatch, metalNote: "", lipFamilies: [], blushFamilies: []
        )
        let expected: [(SeasonResult.Basis, ColourAnalysisRecord.Basis, String)] = [
            (.yourChoices, .yourChoices, "From my drapes, 2 Nov 2026"),
            (.both, .both, "From my drapes and my photo, 2 Nov 2026"),
            (.photoEstimate, .photoEstimate, "An estimate from my photo, 2 Nov 2026. Drape to confirm it."),
        ]
        for (drapingBasis, basis, line) in expected {
            let result = DrapingResult(
                verdict: SeasonResult(season: .deepWinter, runnerUp: nil, confidence: 0.4, reasons: [], basis: drapingBasis),
                palette: palette, choices: []
            )
            let record = ColourAnalysisRecord(result, date: start)
            #expect(record.basis == basis)
            #expect(record.sourceLine(dated: "2 Nov 2026") == line)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            #expect(try decoder.decode(ColourAnalysisRecord.self, from: encoder.encode(record)) == record)
        }
    }

    /// Records saved before the basis had its own field: read from the draping's verdict when it's there,
    /// otherwise left unknown, and the record still loads.
    @Test func olderStoredSeasonsStillSayWhatTheyRestOn() throws {
        let verdict = try JSONEncoder().encode(
            SeasonResult(season: .deepWinter, runnerUp: nil, confidence: 0.3, reasons: [], basis: .photoEstimate)
        ).base64EncodedString()
        func analysis(_ fields: String) throws -> ColourAnalysisRecord {
            try #require(try decode("""
            {"id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "latest": {"date": "2026-11-01T10:00:00Z"},
             "colourAnalysis": {"date": "2026-11-02T10:00:00Z", "seasonName": "Deep Winter"\(fields)}}
            """).colourAnalysis)
        }
        let photoOnly = try analysis(#", "verdictJSON": "\#(verdict)""#)
        #expect(photoOnly.basis == .photoEstimate)
        #expect(photoOnly.sourceLine(dated: "2 Nov 2026") == "An estimate from my photo, 2 Nov 2026. Drape to confirm it.")

        let unknown = try analysis("")
        #expect(unknown.basis == nil)
        #expect(unknown.sourceLine(dated: "2 Nov 2026") == "From my drapes, 2 Nov 2026")

        #expect(try analysis(#", "basis": "both", "verdictJSON": "\#(verdict)""#).basis == .both, "its own field wins")
        #expect(try analysis(#", "basis": "aNewerKind", "verdictJSON": "\#(verdict)""#).basis == .photoEstimate)
        #expect(try analysis(#", "basis": 3"#).basis == nil)
    }

    @Test func appearanceDefaultsAndPersists() throws {
        #expect(ProfileAppearance() == ProfileAppearance(theme: .blush, sticker: .sparkles))
        for theme in ProfileTheme.allCases {
            for sticker in ProfileSticker.allCases {
                let data = try JSONEncoder().encode(ProfileAppearance(theme: theme, sticker: sticker))
                #expect(try JSONDecoder().decode(ProfileAppearance.self, from: data) == ProfileAppearance(theme: theme, sticker: sticker))
            }
        }
    }
}

struct RescanTests {
    @Test func rescanMovesTheLatestIntoHistoryAndCapsIt() throws {
        var profile = PersonalProfile.create(from: answers(try record()), nickname: "", keepsPhoto: false, now: start)
        for i in 1...(PersonalProfile.historyLimit + 3) {
            let date = start.addingTimeInterval(Double(i) * day)
            profile = profile.updated(with: answers(try record(date: date)), now: date).0
        }
        #expect(profile.history.count == PersonalProfile.historyLimit)
        #expect(profile.latest.date == start.addingTimeInterval(Double(PersonalProfile.historyLimit + 3) * day))
        #expect(profile.history.first?.date == profile.latest.date.addingTimeInterval(-day))
        #expect(zip(profile.history, profile.history.dropFirst()).allSatisfy { $0.date > $1.date })
    }

    @Test func keepsConfirmedChoicesAndNuances() throws {
        let deep = DepthConfirmation(choice: .asSeen, level: .deep)
        let original = PersonalProfile.create(
            from: answers(try record(), depth: deep, nuances: [dryLips, twoTone], ownWords: "Ashy shades"),
            nickname: "Sam", keepsPhoto: false, now: start
        )
        let later = start.addingTimeInterval(day)
        let (updated, conflict) = original.updated(
            with: answers(try record(date: later), nuances: [Nuance(kind: .twoToneLips, area: .lips, source: .user), blush], ownWords: "  "),
            now: later
        )
        #expect(conflict == nil)
        #expect(updated.confirmedDepth == deep)
        #expect(updated.nickname == "Sam")
        #expect(updated.ownWords == "Ashy shades")
        // Two-tone lips told again isn't added twice; the new chip is.
        #expect(updated.nuances.map(\.nuance.identity) == [dryLips, twoTone, blush].map(\.identity))
        #expect(updated.nuances.last?.addedAt == later)
        #expect(updated.id == original.id && updated.createdAt == start && updated.updatedAt == later)
    }

    @Test func seasonChangesOnlyWithNewDraping() throws {
        let soft = ColourAnalysisRecord(date: start, seasonName: "Soft Autumn", palette: [PaletteSwatch(name: "sage", hex: "#8F9E7E", role: .main)])
        var first = answers(try record())
        first.colourAnalysis = soft
        let original = PersonalProfile.create(from: first, nickname: "", keepsPhoto: false, now: start)
        #expect(original.colourAnalysis == soft)

        let rescanned = original.updated(with: answers(try record()), now: start).0
        #expect(rescanned.colourAnalysis == soft)

        let deep = ColourAnalysisRecord(date: start.addingTimeInterval(day), seasonName: "Deep Autumn")
        var redrape = answers(try record())
        redrape.colourAnalysis = deep
        #expect(rescanned.updated(with: redrape, now: start).0.colourAnalysis == deep)
    }

    /// A rescan shows their saved words to edit, so the words it ends with, even none, are their current
    /// version.
    @Test func editedOwnWordsReplaceTheSavedOnes() throws {
        let original = PersonalProfile.create(from: answers(try record(), ownWords: "Old"), nickname: "", keepsPhoto: false, now: start)
        var edited = answers(try record(), ownWords: "Old, and new words")
        edited.replacesOwnWords = true
        #expect(original.updated(with: edited, now: start).0.ownWords == "Old, and new words")
        edited.ownWords = nil
        #expect(original.updated(with: edited, now: start).0.ownWords == nil)
    }

    /// Words from a journey that never showed the saved ones (the profile couldn't be read when it began)
    /// go after them, never in their place.
    @Test func newOwnWordsNeverSilentlyReplaceOld() throws {
        let original = PersonalProfile.create(from: answers(try record(), ownWords: "Old"), nickname: "", keepsPhoto: false, now: start)
        let updated = original.updated(with: answers(try record(), ownWords: "New words"), now: start).0
        #expect(updated.ownWords == "Old\n\nNew words")
    }

    @Test func differentDepthIsAskedAboutNotApplied() throws {
        let deep = DepthConfirmation(choice: .asSeen, level: .deep)
        let deeper = DepthConfirmation(choice: .deeper, level: .extraDeep)
        let original = PersonalProfile.create(from: answers(try record(), depth: deep), nickname: "", keepsPhoto: false, now: start)

        let (updated, conflict) = original.updated(with: answers(try record(), depth: deeper), now: start)
        #expect(conflict == deeper)
        #expect(updated.confirmedDepth == deep)

        var kept = updated
        kept.resolveDepth(deeper, replace: false)
        #expect(kept.confirmedDepth == deep)
        var replaced = updated
        replaced.resolveDepth(deeper, replace: true)
        #expect(replaced.confirmedDepth == deeper)
    }

    @Test func sameDepthOrFirstDepthApplies() throws {
        let original = PersonalProfile.create(from: answers(try record()), nickname: "", keepsPhoto: false, now: start)
        let deep = DepthConfirmation(choice: .asSeen, level: .deep)
        let first = original.updated(with: answers(try record(), depth: deep), now: start)
        #expect(first.depthToAskAbout == nil && first.0.confirmedDepth == deep)

        let again = DepthConfirmation(choice: .lighter, level: .deep)
        let second = first.0.updated(with: answers(try record(), depth: again), now: start)
        #expect(second.depthToAskAbout == nil && second.0.confirmedDepth == again)
    }

    @Test func changesMarkMovedColoursAndNewNuances() throws {
        let original = PersonalProfile.create(from: answers(try record(), nuances: [dryLips]), nickname: "", keepsPhoto: false, now: start)
        #expect(original.changes.changedColours.isEmpty && original.changes.newNuances.isEmpty)

        let later = start.addingTimeInterval(day)
        let moved = try record(date: later) { json in
            var skin = json["skin"] as? [String: Any] ?? [:]
            var combined = skin["combined"] as? [String: Any] ?? [:]
            var lab = combined["lab"] as? [String: Any] ?? [:]
            lab["l"] = ((lab["l"] as? Double) ?? 40) + 6
            combined["lab"] = lab
            skin["combined"] = combined
            json["skin"] = skin
        }
        let updated = original.updated(with: answers(moved, nuances: [blush]), now: later).0
        let changes = updated.changes
        #expect(changes.changedColours == [.skin])
        #expect(changes.newNuances == Set(updated.nuances.filter { $0.nuance == blush }.map(\.id)))
    }

    @Test func editsAddRemoveAndRewrite() throws {
        var profile = PersonalProfile.create(
            from: answers(try record(), nuances: [dryLips, twoTone], ownWords: "Old"), nickname: "", keepsPhoto: false, now: start
        )
        let underEyes = try #require(JourneyState.option(id: "underEyes.deeper")).nuance
        profile.applyNuanceEdits(selected: [twoTone.identity, underEyes.identity], ownWords: "  ", now: start)
        #expect(profile.nuances.map(\.nuance.identity) == [twoTone.identity, underEyes.identity])
        #expect(profile.nuances.first?.nuance.source == .scan)
        #expect(profile.ownWords == nil)

        profile.removeNuance(id: try #require(profile.nuances.first?.id))
        #expect(profile.nuances.map(\.nuance.identity) == [underEyes.identity])
        let addedTwice = profile.addNuance(underEyes, now: start)
        #expect(!addedTwice)
    }
}

/// Saving through the app model, with a real scan result and a tiny photo.
@MainActor
struct ProfileSavingTests {
    private func scanned(_ store: ProfileStore?, sample: String = "portrait-1") async throws -> AppModel {
        let model = AppModel(store: store)
        let result = try Samples.result(sample)
        let context = try #require(CGContext(
            data: nil, width: result.imageWidth / 8, height: result.imageHeight / 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 0.6, green: 0.45, blue: 0.35, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let image = try #require(context.makeImage())
        let jpeg = try #require(UIImage(cgImage: image).jpegData(compressionQuality: 0.9))
        model.begin()
        model.scan({ jpeg }, measure: { _ in result })
        for _ in 0..<100 where model.latestOutcome == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        model.startJourney()
        _ = try #require(model.journey)
        return model
    }

    @Test func withoutAStoreNothingLooksSaved() async throws {
        let model = try await scanned(nil)
        model.saveJourney(nickname: "Sam", keepPhoto: false)
        #expect(model.profile == nil)
        #expect(model.storeError != nil)
        #expect(model.path.last == .profile, "stays in the journey")
    }

    @Test func drapingFollowsTheDepthStepAndItsSeasonIsSaved() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let model = try await scanned(store)
        try #require(model.journey?.profile != nil)
        model.continueAfterDepth()
        #expect(model.path.last == .draping)

        let soft = ColourAnalysisRecord(date: start, seasonName: "Soft Autumn")
        model.finishDraping(soft)
        #expect(model.path.last == .noticed)
        // A new person's season waits for the profile to be saved, then goes with it.
        #expect(try store.load() == nil)
        model.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.colourAnalysis == soft)

        // Someone with a profile gets a new season saved as soon as draping ends.
        let again = try await scanned(store)
        let deep = ColourAnalysisRecord(date: start, seasonName: "Deep Autumn")
        again.finishDraping(deep)
        #expect(try store.load()?.colourAnalysis == deep)
    }

    @Test func firstSaveCreatesTheProfileWithoutAPhoto() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let model = try await scanned(store)
        model.journey?.confirmDepth(.asSeen)

        // Whole seconds, as the file keeps them.
        #expect(model.saveJourney(nickname: "Sam", keepPhoto: false, now: start))
        let saved = try #require(try store.load())
        #expect(saved.nickname == "Sam")
        #expect(saved.confirmedDepth != nil)
        #expect(!saved.keepsPhoto)
        #expect(!FileManager.default.fileExists(atPath: store.photoURL.path(percentEncoded: false)))
        #expect(model.profile == saved && model.avatar == nil)
        #expect(model.justSaved && model.path.isEmpty)
    }

    @Test func keptPhotoIsSavedAndDeletedWithTheProfile() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let model = try await scanned(store)

        #expect(model.saveJourney(nickname: "", keepPhoto: true))
        let photo = try #require(store.loadPhoto())
        // A small square crop, not the whole photo.
        let avatar = try #require(model.avatar)
        #expect(avatar.width == 480 && avatar.height == 480)
        #expect(photo.count < 100_000)

        model.deleteProfile()
        #expect(model.profile == nil && model.avatar == nil && model.storeError == nil)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path(percentEncoded: false)))
        #expect(model.latestOutcome == nil && model.journey == nil)
    }

    @Test func choosingInitialsDeletesTheKeptPhoto() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let model = try await scanned(store)
        model.saveJourney(nickname: "", keepPhoto: true)

        model.customise(nickname: "Sam", appearance: ProfileAppearance(theme: .lilac, sticker: .star), usePhoto: false)
        #expect(store.loadPhoto() == nil && model.avatar == nil)
        let saved = try #require(try store.load())
        #expect(saved.appearance == ProfileAppearance(theme: .lilac, sticker: .star) && saved.nickname == "Sam" && !saved.keepsPhoto)

        // The scan saved this session can become the picture again.
        #expect(model.canUsePhoto)
        model.customise(nickname: "Sam", appearance: saved.appearance, usePhoto: true)
        #expect(store.loadPhoto() != nil && model.avatar != nil)
    }

    @Test func aReturningPersonOpensToTheirProfile() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let model = try await scanned(store)
        model.saveJourney(nickname: "Sam", keepPhoto: true)

        let relaunched = AppModel(store: store)
        #expect(relaunched.profile?.nickname == "Sam")
        #expect(relaunched.avatar != nil)
        // A photo from a past session can't be switched to; only a kept one stays.
        #expect(relaunched.canUsePhoto)
        relaunched.customise(nickname: "Sam", appearance: ProfileAppearance(), usePhoto: false)
        #expect(!relaunched.canUsePhoto)
    }

    @Test func rescanWithADifferentDepthAsksFirst() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let first = try await scanned(store)
        first.journey?.confirmDepth(.asSeen)
        first.saveJourney(nickname: "Sam", keepPhoto: false)
        let confirmed = try #require(first.profile?.confirmedDepth)

        let second = try await scanned(store)
        second.journey?.confirmDepth(.deeper)
        let asked = try #require(second.journey?.state.depth)
        try #require(asked.level != confirmed.level)

        #expect(!second.saveJourney(nickname: "", keepPhoto: false))
        #expect(second.pendingDepth == asked)
        // Nothing is written until they answer.
        #expect(try store.load()?.history.isEmpty == true)

        second.resolvePendingDepth(replace: false)
        let saved = try #require(try store.load())
        #expect(saved.confirmedDepth == confirmed)
        #expect(saved.history.count == 1)
        #expect(second.pendingDepth == nil)
    }

    /// A rescan starts from their earlier "not me" on the undertone and keeps it unless they change it;
    /// answering the depth never counts as agreeing.
    @Test func rescanKeepsAnEarlierNotMeOnTheUndertone() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let first = try await scanned(store)
        let reading = try #require(first.journey?.reading)
        guard case .stated = reading.undertone else {
            Issue.record("portrait-1 should read an undertone")
            return
        }
        first.journey?.setUndertone(agreed: false)
        first.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.undertoneAgreed == false)

        let second = try await scanned(store)
        #expect(second.journey?.state.undertoneAgreed == false, "starts from their earlier answer")
        second.journey?.confirmDepth(.asSeen)
        #expect(second.journey?.state.undertoneAgreed == false, "the depth answer doesn't change it")
        second.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.undertoneAgreed == false)

        let third = try await scanned(store)
        third.journey?.setUndertone(agreed: true)
        third.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.undertoneAgreed == true)

        // Someone who never said "not me" starts unanswered, and the depth answer leaves it so.
        let fresh = try await scanned(temporaryStore())
        fresh.journey?.confirmDepth(.asSeen)
        #expect(fresh.journey?.state.undertoneAgreed == nil)
    }

    /// A rescan starts with the words they saved, so changing them is something they see and do.
    @Test func rescanStartsWithTheirSavedWords() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let first = try await scanned(store)
        #expect(first.journey?.state.ownWords == "")
        first.journey?.state.ownWords = "Foundation goes ashy on me."
        first.saveJourney(nickname: "", keepPhoto: false)

        let second = try await scanned(store)
        let journey = try #require(second.journey)
        #expect(journey.state.ownWords == "Foundation goes ashy on me.")
        journey.state.ownWords += " Blush vanishes too."
        second.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.ownWords == "Foundation goes ashy on me. Blush vanishes too.")

        // Clearing the words they were shown removes them, as it does in the profile's own editor.
        let third = try await scanned(store)
        third.journey?.state.ownWords = ""
        third.saveJourney(nickname: "", keepPhoto: false)
        #expect(try store.load()?.ownWords == nil)
    }

    /// "Not now" on the portrait leaves without writing anything: a new person still has no profile, and
    /// a returning person's saved profile is exactly as it was.
    @Test func leavingThePortraitSavesNothing() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let new = try await scanned(store)
        new.journey?.confirmDepth(.asSeen)
        new.journey?.state.ownWords = "Mine"
        new.go(to: .portrait)
        #expect(new.leaveJourneyMessage == "Your answers from this scan won't be kept.")
        new.leaveJourney()
        #expect(new.journey == nil && new.latestOutcome == nil && new.path.isEmpty)
        #expect(new.profile == nil && !store.hasProfile)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path(percentEncoded: false)))

        let first = try await scanned(store)
        first.saveJourney(nickname: "Sam", keepPhoto: false)
        let before = try Data(contentsOf: store.profileURL)
        let returning = try await scanned(store)
        returning.journey?.confirmDepth(.deeper)
        returning.journey?.state.ownWords = "Someone else's words"
        returning.go(to: .portrait)
        #expect(returning.leaveJourneyMessage == "Your answers from this scan won't be kept.")
        returning.leaveJourney()
        #expect(try Data(contentsOf: store.profileURL) == before)
        #expect(returning.profile == (try store.load()) && returning.path.isEmpty && returning.journey == nil)
    }

    /// A returning person's new season is saved as soon as draping ends, so leaving says it stays rather
    /// than claiming nothing is kept.
    @Test func leavingAfterDrapingSaysTheSeasonStays() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        let first = try await scanned(store)
        first.saveJourney(nickname: "", keepPhoto: false)

        let returning = try await scanned(store)
        returning.continueAfterDepth()
        returning.finishDraping(ColourAnalysisRecord(date: start, seasonName: "Deep Autumn"))
        #expect(returning.leaveJourneyMessage
            == "Your new season is already in your profile. Your other answers from this scan won't be kept.")
        returning.leaveJourney()
        #expect(try store.load()?.colourAnalysis?.seasonName == "Deep Autumn")
    }

    @Test func unreadableProfileIsKeptAsideWhenANewOneIsSaved() async throws {
        let store = temporaryStore()
        defer { try? store.deleteEverything() }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.profileURL)

        let model = try await scanned(store)
        #expect(model.profile == nil && model.storeError != nil)
        model.saveJourney(nickname: "", keepPhoto: false)
        #expect(model.profile != nil && model.storeError == nil)
        #expect(try Data(contentsOf: store.unreadableURL) == Data("{".utf8))
    }
}

/// Every profile theme keeps the ink text readable (WCAG AA, 4.5:1) in light and dark mode.
struct ThemeContrastTests {
    private func luminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ c: CGFloat) -> Double {
            let c = Double(c)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func inkIsReadableOnEveryTheme(style: UIUserInterfaceStyle) throws {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let ink = try named("ThemeInk", traits)
        let secondary = try named("ThemeInkSecondary", traits)
        let accent = try named("AccentColor", traits)
        for theme in ProfileTheme.allCases {
            let fill = theme.uiColor.resolvedColor(with: traits)
            #expect(contrast(ink, fill) >= 4.5, "ink on \(theme.name)")
            #expect(contrast(secondary, fill) >= 4.5, "secondary ink on \(theme.name)")
            #expect(contrast(accent, fill) >= 4.5, "accent on \(theme.name)")
        }
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func inkIsReadableOnEveryAppSurface(style: UIUserInterfaceStyle) throws {
        let traits = UITraitCollection(userInterfaceStyle: style)
        for surface in ["ThemeBackground", "ThemeSurface", "ThemeNeutral", "ThemeBlush", "ThemePeach", "ThemeLilac"] {
            for text in ["ThemeInk", "ThemeInkSecondary", "AccentColor"] {
                #expect(contrast(try named(text, traits), try named(surface, traits)) >= 4.5, "\(text) on \(surface)")
            }
        }
        #expect(contrast(try named("AccentLabel", traits), try named("AccentColor", traits)) >= 4.5)
    }

    /// An asset colour as it looks in `traits`; asset colours stay dynamic until resolved.
    private func named(_ name: String, _ traits: UITraitCollection) throws -> UIColor {
        try #require(UIColor(named: name, in: .main, compatibleWith: traits)).resolvedColor(with: traits)
    }
}
