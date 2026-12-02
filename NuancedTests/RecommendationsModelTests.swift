import Foundation
import Recs
import Testing
@testable import Nuanced

@MainActor
struct RecommendationsModelTests {
    struct Offline: CatalogueSource {
        func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
            throw URLError(.notConnectedToInternet)
        }
    }

    /// Offline until switched on.
    struct Switchable: CatalogueSource {
        actor Connection {
            var online = false
            func connect() { online = true }
        }

        let connection = Connection()

        func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
            guard await connection.online else { throw URLError(.notConnectedToInternet) }
            return try await FakeCatalogueSource().download(category: category, market: market)
        }
    }

    /// Holds one category's download until released.
    struct Held: CatalogueSource {
        actor Gate {
            private var waiting: [CheckedContinuation<Void, Never>] = []
            private var open = false
            var hasWaiter: Bool { !waiting.isEmpty }

            func pass() async {
                if open { return }
                await withCheckedContinuation { waiting.append($0) }
            }

            func release() {
                open = true
                waiting.forEach { $0.resume() }
                waiting = []
            }
        }

        let gate = Gate()
        let held: MakeupCategory

        func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
            if category == held { await gate.pass() }
            return try await FakeCatalogueSource().download(category: category, market: market)
        }
    }

    private static func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "RecommendationsModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private static func setup(_ source: any CatalogueSource, live: Bool = false, store: CatalogueStore? = nil) -> CatalogueSetup {
        CatalogueSetup(
            kind: live ? .live(projectURL: URL(string: "https://example.supabase.co")!) : .sample,
            repository: CatalogueRepository(source: source, store: store ?? CatalogueStore(directory: directory()))
        )
    }

    private static func model(
        _ source: any CatalogueSource = FakeCatalogueSource(), sample: String = "portrait-1", live: Bool = false,
        store: CatalogueStore? = nil
    ) throws -> RecommendationsModel {
        RecommendationsModel(
            profile: try RecommendationsMappingTests.profile(sample), market: .canada,
            setup: setup(source, live: live, store: store))
    }

    struct NotLoaded: Error, CustomStringConvertible {
        let state: RecommendationsModel.State
        var description: String { "expected loaded, got \(state)" }
    }

    private func loaded(_ model: RecommendationsModel) throws -> RecommendationsModel.Loaded {
        guard case .loaded(let loaded) = model.state else { throw NotLoaded(state: model.state) }
        return loaded
    }

    @Test func startsLoading() throws {
        #expect(try Self.model().state == .loading)
    }

    @Test func sampleCatalogueLoadsAndSaysSo() async throws {
        let model = try Self.model()
        await model.load()
        let loaded = try loaded(model)
        #expect(model.isSample)
        #expect(!loaded.isStale)
        #expect(loaded.category == .lips && loaded.market == .canada)
        #expect(!loaded.suggestions.isEmpty)
        #expect(loaded.result.recommendations.allSatisfy { $0.product.category == .lips && $0.offer?.currency == .cad })
    }

    @Test func liveSetupIsNotCalledSample() async throws {
        let model = try Self.model(live: true)
        await model.load()
        #expect(!model.isSample)
        _ = try loaded(model)
    }

    @Test func savedCopyIsShownAsStaleWhenItCantBeRefreshed() async throws {
        let store = CatalogueStore(directory: Self.directory())
        let saved = Date(timeIntervalSinceNow: -10 * 24 * 3600)
        try store.save(StoredCatalogue(
            category: .lips, market: .canada, downloadedAt: saved,
            products: RecsSamples.catalogue.filter { $0.category == .lips }))
        let model = try Self.model(Offline(), live: true, store: store)
        await model.load()
        let loaded = try loaded(model)
        #expect(loaded.isStale)
        #expect(abs(loaded.downloadedAt.timeIntervalSince(saved)) < 1)
        #expect(!loaded.suggestions.isEmpty)
    }

    @Test func unavailableOfflineWithNothingSavedThenRetryLoads() async throws {
        let source = Switchable()
        let model = try Self.model(source)
        await model.load()
        #expect(model.state == .unavailable)

        let before = model.request
        await source.connection.connect()
        model.retry()
        #expect(model.request != before)
        await model.load()
        #expect(try !loaded(model).isStale)
    }

    @Test func needsAScanWithoutAColourReading() async throws {
        var profile = try RecommendationsMappingTests.profile()
        profile.latest.colourProfile = nil
        let model = RecommendationsModel(profile: profile, market: .canada, setup: Self.setup(FakeCatalogueSource()))
        await model.load()
        #expect(model.state == .needsScan)
    }

    @Test func nothingInTheCategoryIsItsOwnState() async throws {
        let model = try Self.model(FakeCatalogueSource(products: []))
        await model.load()
        let loaded = try loaded(model)
        #expect(loaded.result.recommendations.isEmpty)
        #expect(loaded.nothingSuitable)
        #expect(!loaded.notes.contains { $0.contains("doesn't have anything") }, "shown once, by the empty state")
        #expect(RecsWording.nothingSuitable(loaded).text.contains("anything in Lips for Canada"))
    }

    /// A range without deep shades is shown, marked as the brand's gap, and nothing is called suitable.
    @Test func rangesThatMissTheirShadeAreShownNotHidden() async throws {
        let noDeepShades = try #require(RecsSamples.catalogue.first { $0.id == "sample-beauty/soft-matte-foundation" })
        let model = try Self.model(FakeCatalogueSource(products: [noDeepShades]))
        model.category = .foundationConcealer
        await model.load()
        let loaded = try loaded(model)
        #expect(loaded.nothingSuitable)
        #expect(loaded.gaps.map(\.product.id) == [noDeepShades.id])
        #expect(loaded.gaps.first?.shade == nil)
        #expect(loaded.gaps.first?.range?.summary.hasPrefix("This range doesn't make your shade.") == true)
        #expect(RecsWording.nothingSuitable(loaded).text.contains("not something about you"))
    }

    @Test func eachCategoryAndMarketLoadsItsOwnProducts() async throws {
        let model = try Self.model()
        for market in Market.allCases {
            for category in MakeupCategory.allCases {
                model.market = market
                model.category = category
                await model.load()
                let loaded = try loaded(model)
                #expect(loaded.category == category && loaded.market == market)
                #expect(loaded.result.recommendations.allSatisfy {
                    $0.product.category == category && $0.offer == $0.product.offer(in: market)
                })
            }
        }
    }

    @Test func lipsShowTheirNude() async throws {
        let model = try Self.model()
        await model.load()
        #expect(try loaded(model).result.yourNude != nil)
    }

    /// Switching category while the first is still downloading: the older answer never replaces the newer.
    @Test func anOlderRequestNeverOverwritesANewerOne() async throws {
        let source = Held(held: .lips)
        let model = try Self.model(source)
        let first = Task { await model.load() }
        var spins = 0
        while !(await source.gate.hasWaiter) {
            spins += 1
            try #require(spins < 10_000, "the lips download never started")
            await Task.yield()
        }
        model.category = .eyes
        await model.load()
        #expect(try loaded(model).category == .eyes)

        await source.gate.release()
        await first.value
        #expect(try loaded(model).category == .eyes)
    }
}

/// The one switch between the sample and live catalogues.
struct RecommendationsSetupTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "RecommendationsSetupTests")

    /// A legacy Supabase key's shape, with only the claim that matters.
    private func jwt(role: String) -> String {
        let payload = Data(#"{"iss":"supabase","role":"\#(role)"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(payload).signature"
    }

    @Test func nothingConfiguredMeansSample() {
        #expect(CatalogueSetup(info: [:], directory: directory).kind == .sample)
        #expect(CatalogueSetup(info: [CatalogueSetup.hostKey: "", CatalogueSetup.apiKeyKey: ""], directory: directory).isSample)
        #expect(CatalogueSetup(info: [CatalogueSetup.hostKey: "abcd.supabase.co"], directory: directory).isSample)
        #expect(CatalogueSetup(info: [CatalogueSetup.apiKeyKey: "sb_publishable_x"], directory: directory).isSample)
    }

    @Test func aHostAndPublicKeyTurnTheLiveCatalogueOn() {
        let publishable = CatalogueSetup(
            info: [CatalogueSetup.hostKey: " abcd.supabase.co ", CatalogueSetup.apiKeyKey: "sb_publishable_abc123"],
            directory: directory)
        #expect(publishable.kind == .live(projectURL: URL(string: "https://abcd.supabase.co")!))

        let anon = CatalogueSetup(info: [CatalogueSetup.hostKey: "abcd.supabase.co", CatalogueSetup.apiKeyKey: jwt(role: "anon")], directory: directory)
        #expect(!anon.isSample)
    }

    @Test(arguments: ["sb_secret_abc123", "service_role", "authenticated", "not-a-key", "a.b.c", ""])
    func keysThatBypassRowSecurityOrArentKeysAreRefused(key: String) {
        let value = ["service_role", "authenticated"].contains(key) ? jwt(role: key) : key
        #expect(!CatalogueSetup.isPublicKey(value))
        #expect(CatalogueSetup(info: [CatalogueSetup.hostKey: "abcd.supabase.co", CatalogueSetup.apiKeyKey: value], directory: directory).isSample)
    }

    @Test(arguments: ["https://abcd.supabase.co", "abcd.supabase.co/rest/v1", "abcd supabase", "abcd.supabase.co?x=1"])
    func onlyABareHostIsAccepted(host: String) {
        #expect(CatalogueSetup.liveSettings([CatalogueSetup.hostKey: host, CatalogueSetup.apiKeyKey: "sb_publishable_x"]) == nil)
    }

    @Test func marketFollowsTheRegionWithCanadaOtherwise() {
        #expect(Market.from(region: .unitedStates) == .unitedStates)
        #expect(Market.from(region: .canada) == .canada)
        #expect(Market.from(region: .unitedKingdom) == .canada)
        #expect(Market.from(region: nil) == .canada)
    }
}
