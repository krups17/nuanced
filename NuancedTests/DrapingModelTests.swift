import CoreGraphics
import FaceScan
import Foundation
import SwiftUI
import Testing
import ToneProfile
@testable import Nuanced

@MainActor
struct DrapingModelTests {
    private func model(_ sample: String = "portrait-1", script: DrapingScript? = nil) throws -> DrapingModel {
        let scan = try Samples.result(sample)
        let context = try #require(CGContext(
            data: nil, width: 40, height: 50, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let photo = try #require(context.makeImage())
        let profile = try ToneProfiler().profile(scan)
        let model = DrapingModel(script: script ?? .forPerson(profile, confirmedDepth: nil), photo: photo, scan: scan)
        model.layout = DrapeLayout(anchors: model.anchors, viewSize: CGSize(width: 393, height: 852), insets: EdgeInsets(top: 120, leading: 12, bottom: 340, trailing: 12))
        return model
    }

    @Test func theGuessOnlyShowsAfterAPick() throws {
        let model = try model()
        #expect(model.feedback == nil)
        model.next()
        #expect(model.sequence.stage != .opener)
        #expect(model.feedback == nil, "nothing about the photo's guess before they choose")
        #expect(model.line == nil)
        model.choose()
        #expect(model.feedback != nil)
        #expect(model.line != nil)
        #expect(model.picks == 1)
    }

    @Test func aWholeDrapingEndsInTheirSeason() throws {
        let model = try model("portrait-6")
        var guardrail = 0
        while !model.sequence.isRevealed && guardrail < 20 {
            guardrail += 1
            if model.sequence.stage != .opener { model.choose() }
            model.next()
        }
        #expect(model.sequence.isRevealed)
        let result = try #require(model.result)
        #expect(result.choices == model.sequence.orderedChoices)
        #expect(!result.choices.isEmpty)
        #expect(result.verdict.basis != .photoEstimate)
        #expect(result.palette.season == result.verdict.season)
        #expect(model.back(), "back from the reveal returns to the last cloths")
        #expect(!model.sequence.isRevealed)
    }

    @Test func resumesOnlyForTheSameScan() throws {
        let first = try model("portrait-1")
        first.next()
        first.choose()
        let saved = try JSONDecoder().decode(DrapingProgress.self, from: JSONEncoder().encode(first.progress))

        let again = try model("portrait-1")
        again.resume(saved)
        #expect(again.sequence == first.sequence)
        #expect(again.openerHandedOver, "a resumed draping doesn't replay the guided opener")

        let someoneElse = try model("portrait-6")
        someoneElse.resume(saved)
        #expect(someoneElse.sequence.stage == .opener)
        #expect(someoneElse.sequence.orderedChoices.isEmpty)

        let started = try model("portrait-1")
        started.start()
        started.resume(saved)
        #expect(started.sequence.stage == .opener, "never swapped underneath a running draping")
        started.stop()
    }

    @Test func flipsLandAfterTheClothHasMoved() async throws {
        let model = try model()
        model.reduceMotion = true
        model.next()
        let first = model.topCloth?.id
        #expect(model.sequence.canLift)
        model.flip()
        #expect(model.motion != nil)
        #expect(model.topCloth?.id == first, "the drape underneath shows only once the top one is away")
        model.flip()
        try await Task.sleep(for: .seconds(0.6))
        #expect(model.motion == nil)
        #expect(model.topCloth?.id != first)
        #expect(model.flips == 1, "a second flip while one was moving is ignored")
        model.putBack()
        #expect(model.topCloth?.id == first, "putting back lays it straight on top")
        try await Task.sleep(for: .seconds(0.6))
        #expect(model.motion == nil)
        #expect(model.flips == 2)
    }

    @Test func aDragPastAThirdLiftsTheDrapeAndAShortOneLaysItBack() async throws {
        let model = try model()
        model.next()
        let first = model.topCloth?.id
        model.dragChanged(CGSize(width: -30, height: 0))
        #expect(model.drag?.side == .trailing)
        model.dragEnded(translation: CGSize(width: -30, height: 0), predicted: CGSize(width: -35, height: 0), velocity: .zero)
        try await Task.sleep(for: .seconds(0.6))
        #expect(model.topCloth?.id == first)

        model.dragChanged(CGSize(width: -200, height: 10))
        model.dragEnded(translation: CGSize(width: -200, height: 10), predicted: CGSize(width: -420, height: 10), velocity: CGSize(width: -1500, height: 0))
        try await Task.sleep(for: .seconds(0.9))
        #expect(model.topCloth?.id != first)
    }

    /// SwiftUI never calls `onEnded` for a cancelled drag (an alert, a call, Control Center, the app
    /// leaving the foreground). The cloth must not stay half-turned with the controls dead.
    @Test func aCancelledDragLaysTheClothBackAndFlippingWorksAgain() async throws {
        let model = try model()
        model.next()
        let first = model.topCloth?.id
        model.dragChanged(CGSize(width: -150, height: 0))
        #expect(model.drag != nil)
        model.flip()
        #expect(model.motion == nil, "a held drag blocks a flip")

        model.dragCancelled()
        #expect(model.drag == nil)
        try await Task.sleep(for: .seconds(0.6))
        #expect(model.motion == nil)
        #expect(model.topCloth?.id == first, "laid back, not lifted")
        model.flip()
        try await Task.sleep(for: .seconds(0.9))
        #expect(model.topCloth?.id != first, "flipping works again")
        #expect(model.flips == 1)
    }

    /// Leaving the screen mid-drag clears it too, so coming back the cloth lies flat and flips.
    @Test func stoppingMidDragClearsThePull() async throws {
        let model = try model()
        model.next()
        let first = model.topCloth?.id
        model.dragChanged(CGSize(width: -150, height: 0))
        model.stop()
        #expect(model.drag == nil)
        #expect(model.frame(at: .now).top == .resting)
        model.start()
        model.flip()
        try await Task.sleep(for: .seconds(0.9))
        #expect(model.topCloth?.id != first)
        model.stop()
    }

    @Test func theOpenersLastClothOnlyGivesALittle() async throws {
        let model = try model()
        model.reduceMotion = true
        var guardrail = 0
        while model.sequence.canLift && guardrail < 10 {
            guardrail += 1
            model.flip()
            try await Task.sleep(for: .seconds(0.4))
        }
        #expect(model.sequence.openerFinished)
        model.reduceMotion = false
        model.dragChanged(CGSize(width: -200, height: 0))
        #expect(abs(model.drag?.offset.dx ?? 0) == 50)
    }

    /// The "just not yours" line is only ever said about a drape the plan marked as clashing.
    @Test func anOpenerWithoutAClashNeverCallsADrapeWrong() async throws {
        let base = DrapingSamples.script(.soft)
        let suits = base.opener.cloths.filter { $0.guess == .flattering }
        let opener = DrapeStep(id: "opener", question: "", teaches: "", cloths: suits, dimension: .overall)
        let script = DrapingScript(
            opener: opener, nextRound: base.nextRound, metals: base.metals, predicted: base.predicted,
            verdict: base.verdict, palette: base.palette
        )
        let model = try model(script: script)
        model.start()
        try await Task.sleep(for: .seconds(2.6))
        #expect(model.line != DrapingCopy.clashFallback)
        #expect(model.line == suits.first?.why)
        model.stop()
    }

    /// Leaving part-way through the guided opener and coming back hands it over instead of replaying it
    /// from a drape that isn't the clash.
    @Test func comingBackMidOpenerHandsOver() async throws {
        let model = try model()
        model.reduceMotion = true
        model.start()
        // The guide holds the clash for a beat, then flips it away itself.
        try await Task.sleep(for: .seconds(6.2))
        #expect(model.sequence.canPutBack)
        #expect(!model.openerHandedOver)
        model.stop()
        model.start()
        #expect(model.openerHandedOver)
        #expect(model.line != DrapingCopy.openerIntro, "the guided opener didn't start again")
        try await Task.sleep(for: .seconds(2.6))
        #expect(model.line != DrapingCopy.openerIntro)
        #expect(model.line != DrapingCopy.clashFallback)
        model.stop()
    }

    /// A store in its own temporary folder (with a space, like "Application Support") and preferences.
    private func temporaryStore() throws -> (store: DrapingProgressStore, defaults: UserDefaults, suite: String) {
        let suite = "DrapingModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appending(path: "Draping Tests \(UUID().uuidString)", directoryHint: .isDirectory)
        return (DrapingProgressStore(directory: directory, legacyDefaults: defaults), defaults, suite)
    }

    /// Read through a new URL, so the answer comes from the disk and not from a cached value.
    private func isExcludedFromBackup(_ url: URL) throws -> Bool {
        try URL(filePath: url.path(percentEncoded: false)).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    @Test func progressIsKeptUntilClearedAndResumesTheSameScan() throws {
        let (store, defaults, suite) = try temporaryStore()
        defer {
            store.clear()
            defaults.removePersistentDomain(forName: suite)
        }
        #expect(store.load() == nil)

        let first = try model("portrait-1")
        first.next()
        first.choose()
        store.save(first.progress)
        #expect(store.load() == first.progress)

        let again = try model("portrait-1")
        again.resume(store.load())
        #expect(again.sequence == first.sequence)

        store.clear()
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path(percentEncoded: false)))
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("not a draping".utf8).write(to: store.fileURL)
        #expect(store.load() == nil, "unreadable progress starts afresh")
    }

    /// The progress holds the measured skin colour and every pick: it stays out of iCloud and computer
    /// backups, and never in the (backed-up) preferences.
    @Test func progressIsKeptOutOfBackups() throws {
        let (store, defaults, suite) = try temporaryStore()
        defer {
            store.clear()
            defaults.removePersistentDomain(forName: suite)
        }
        store.save(try model().progress)
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path(percentEncoded: false)))
        #expect(try isExcludedFromBackup(store.directory))
        #expect(defaults.object(forKey: DrapingProgressStore.legacyKey) == nil)

        // Cleared and saved again: the new folder is left out too.
        store.clear()
        store.save(try model().progress)
        #expect(try isExcludedFromBackup(store.directory))
    }

    /// Progress an earlier version left in the preferences is removed, not resumed.
    @Test func progressLeftInThePreferencesIsRemoved() throws {
        let (store, defaults, suite) = try temporaryStore()
        defer {
            store.clear()
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set(try JSONEncoder().encode(try model().progress), forKey: DrapingProgressStore.legacyKey)
        #expect(store.load() == nil)
        #expect(defaults.object(forKey: DrapingProgressStore.legacyKey) == nil)

        defaults.set(Data("old".utf8), forKey: DrapingProgressStore.legacyKey)
        store.clear()
        #expect(defaults.object(forKey: DrapingProgressStore.legacyKey) == nil)
    }

    /// What a profile delete calls: nothing the draping kept survives it, wherever it was kept.
    @Test func deleteEverythingClearsTheKeptDraping() throws {
        let model = try model()
        let store = DrapingProgressStore.standard
        store.save(model.progress)
        #expect(store.load() != nil)
        #expect(try isExcludedFromBackup(store.directory))
        UserDefaults.standard.set(Data("old".utf8), forKey: DrapingProgressStore.legacyKey)
        DrapingProgressStore.deleteEverything()
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path(percentEncoded: false)))
        #expect(UserDefaults.standard.object(forKey: DrapingProgressStore.legacyKey) == nil)
    }
}
