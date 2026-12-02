import Foundation
import Testing
@testable import Recs

@Suite struct CatalogueDecodingTests {
    @Test func theSampleCatalogueDecodesWithEveryValueKnown() throws {
        let all = RecsSamples.catalogue
        #expect(all.count == 14)
        #expect(Set(all.map(\.category)) == Set(MakeupCategory.allCases))
        #expect(all.allSatisfy { $0.productType != .unknown && $0.productType.category == $0.category })
        #expect(all.allSatisfy { $0.markets == $0.offers.keys.sorted() })
        #expect(all.allSatisfy { p in p.shades.allSatisfy { $0.productId == p.id && $0.id.hasPrefix(p.id + "/") } })
        #expect(all.contains { $0.stale } && all.contains { $0.shades.contains(where: \.stale) })
        #expect(all.allSatisfy { $0.deepSkin.evidence != .unknown })
        let flags = all.flatMap(\.shades).flatMap(\.flags).map(\.flag)
        #expect(!flags.isEmpty && !flags.contains(.unknown))
        let liner = try #require(all.first { $0.id == "example-cosmetics/satin-lip-liner" })
        #expect(liner.shades[0].shadeColor.hex == nil && liner.shades[0].shadeColor.method == .unknown)
        #expect(liner.offer(in: .canada)?.price == 9.5 && liner.offer(in: .unitedStates) == nil)
        // Every piece of research text in the sample says it's sample data.
        let texts = all.flatMap { p in p.nuanceNotes.map(\.note) + [p.deepSkin.summary].compactMap(\.self) }
        #expect(texts.allSatisfy { $0.hasPrefix("SAMPLE DATA.") })
        #expect(all.flatMap { $0.offers.values.flatMap(\.buyLinks) }.allSatisfy { $0.url.hasPrefix("https://shop.example/") })
    }

    @Test func aRealPostgRESTPageDecodes() throws {
        // Captured from PostgREST v12 with the migration applied and the function's fixture rows saved.
        let page = try CatalogueJSON.decoder().decode(LossyProductPage.self, from: fixtureData("postgrest-page"))
        #expect(page.skipped == 0)
        let p = try #require(page.products.first)
        #expect(p.id == "sample-beauty/velvet-cream-lipstick")
        #expect(p.shades.map(\.shadeName) == ["Cocoa Rose", "Deep Fig"])
        #expect(p.offer(in: .canada)?.buyLinks.first?.store == "Shoppers Drug Mart")
        #expect(p.firstSeenAt == ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z"))
    }

    @Test(arguments: [
        ("2026-12-01T10:00:00Z", 0.0), ("2026-12-01T10:00:00+00:00", 0), ("2026-12-01T10:00:00.250+00:00", 0.25),
        ("2026-12-01T10:00:00.123456+00:00", 0.123), ("2026-12-01T05:00:00.5-05:00", 0.5),
    ])
    func timestampsInEveryFormatPostgresAndThisPackageWrite(text: String, fraction: Double) throws {
        let date = try #require(CatalogueJSON.parseDate(text))
        let base = try #require(ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z"))
        #expect(abs(date.timeIntervalSince(base) - fraction) < 0.0005)
    }

    @Test func badTimestampsAreRejected() {
        for text in ["2026-12-01", "yesterday", "2026-12-01T10:00:00.abc+00:00", "2026-12-01T10:00:00.+00:00", ""] {
            #expect(CatalogueJSON.parseDate(text) == nil, "\(text)")
        }
    }

    @Test func valuesThisBuildDoesntKnowDecodeAsUnknown() throws {
        var json = try JSONSerialization.jsonObject(with: fixtureData("postgrest-page")) as! [[String: Any]]
        json[0]["product_type"] = "lipOil"
        var formula = json[0]["formula"] as! [String: Any]
        formula["finish"] = "velvetBlur"
        json[0]["formula"] = formula
        json[0]["nuance_notes"] = [["kind": "freckles", "handling": "mixed", "note": "n", "sourceUrls": []]]
        let p = try CatalogueJSON.decoder().decode([CatalogueProduct].self, from: JSONSerialization.data(withJSONObject: json))[0]
        #expect(p.productType == .unknown && p.formula.finish == .unknown)
        #expect(p.nuanceNotes[0].kind == "freckles" && p.nuanceNotes[0].handling == .unknown)
    }

    @Test func aRowThisBuildCantReadIsSkippedAndCountedNotFatal() throws {
        var json = try JSONSerialization.jsonObject(with: fixtureData("postgrest-page")) as! [[String: Any]]
        var broken = json[0]
        broken["category"] = "nails"
        var missing = json[0]
        missing.removeValue(forKey: "shades")
        json = [broken, json[0], missing]
        let page = try CatalogueJSON.decoder().decode(LossyProductPage.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(page.products.count == 1)
        #expect(page.skipped == 2)
        #expect(page.firstError?.contains("nails") == true)
    }

    @Test func encodingThenDecodingGivesTheSameCatalogue() throws {
        let data = try CatalogueJSON.encoder().encode(RecsSamples.catalogue)
        let back = try CatalogueJSON.decoder().decode([CatalogueProduct].self, from: data)
        // Encoded dates drop fractional seconds.
        func trimmed(_ ps: [CatalogueProduct]) -> [CatalogueProduct] {
            ps.map { p in
                var p = p
                p.lastVerifiedAt = Date(timeIntervalSince1970: p.lastVerifiedAt.timeIntervalSince1970.rounded(.down))
                return p
            }
        }
        #expect(trimmed(back) == trimmed(RecsSamples.catalogue))
    }
}

@Suite struct CatalogueStoreTests {
    @Test func savesAndLoadsEachCategoryAndMarketSeparately() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CatalogueStore(directory: dir.appending(path: "nested"))
        #expect(try store.load(category: .lips, market: .canada) == nil)
        let lips = StoredCatalogue(
            category: .lips, market: .canada, downloadedAt: testDate,
            products: RecsSamples.catalogue.filter { $0.category == .lips })
        try store.save(lips)
        #expect(try store.load(category: .lips, market: .canada) == lips)
        #expect(try store.load(category: .lips, market: .unitedStates) == nil)
        #expect(try store.load(category: .eyes, market: .canada) == nil)
    }

    @Test func anEmptyCatalogueIsStoredAsEmptyNotMissing() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CatalogueStore(directory: dir)
        try store.save(StoredCatalogue(category: .eyes, market: .unitedStates, downloadedAt: testDate, products: []))
        let loaded = try #require(try store.load(category: .eyes, market: .unitedStates))
        #expect(loaded.products.isEmpty)
    }

    @Test func anUnreadableOrMislabelledFileThrows() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CatalogueStore(directory: dir)
        try Data("{not json".utf8).write(to: store.fileURL(category: .lips, market: .canada))
        #expect(throws: (any Error).self) { try store.load(category: .lips, market: .canada) }
        try store.save(StoredCatalogue(category: .eyes, market: .canada, downloadedAt: testDate, products: []))
        try FileManager.default.removeItem(at: store.fileURL(category: .lips, market: .canada))
        try FileManager.default.copyItem(
            at: store.fileURL(category: .eyes, market: .canada), to: store.fileURL(category: .lips, market: .canada))
        #expect(throws: CatalogueError.self) { try store.load(category: .lips, market: .canada) }
    }
}

/// Replies to each request in turn and records them.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(Int, Data)]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [(Int, Data)]) { self.replies = replies }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (status, body) = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? (500, Data()) : replies.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }
}

@Suite struct SupabaseCatalogueSourceTests {
    let project = URL(string: "https://project-ref.supabase.co")!

    func page(_ products: [CatalogueProduct]) throws -> Data { try CatalogueJSON.encoder().encode(products) }

    var foundations: [CatalogueProduct] {
        (1...5).map { i in product(.foundation, id: "brand/foundation-\(i)", hex: "#92705B") }
    }

    @Test func asksForOneCategoryInOneMarketWithShadesAndNoStaleRows() throws {
        let source = SupabaseCatalogueSource(projectURL: project, apiKey: "legacy.anon.jwt", pageSize: 50)
        let request = source.request(category: .foundationConcealer, market: .canada, offset: 100)
        let url = try #require(request.url)
        #expect(url.path() == "/rest/v1/catalogue_products")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(query == [
            "select": "*,shades:catalogue_shades(*)", "category": "eq.foundationConcealer", "markets": "cs.{CA}",
            "stale": "is.false", "shades.stale": "is.false", "order": "id.asc", "shades.order": "id.asc",
            "limit": "50", "offset": "100",
        ])
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "apikey") == "legacy.anon.jwt")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer legacy.anon.jwt")
    }

    @Test func aPublishableKeyIsSentTheWaySupabaseJSSendsItToTheRESTAPI() {
        let source = SupabaseCatalogueSource(projectURL: project, apiKey: "sb_publishable_example")
        let request = source.request(category: .lips, market: .unitedStates, offset: 0)
        #expect(request.value(forHTTPHeaderField: "apikey") == "sb_publishable_example")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sb_publishable_example")
    }

    @Test func pagesUntilAShortPage() async throws {
        let all = foundations
        let transport = FakeTransport([(200, try page(Array(all[0..<2]))), (200, try page(Array(all[2..<4]))), (200, try page([all[4]]))])
        let source = SupabaseCatalogueSource(projectURL: project, apiKey: "k", transport: transport, pageSize: 2)
        let download = try await source.download(category: .foundationConcealer, market: .canada)
        #expect(download.products.map(\.id) == all.map(\.id))
        #expect(transport.requests.compactMap { $0.url?.query()?.split(separator: "&").last.map(String.init) } == [
            "offset=0", "offset=2", "offset=4",
        ])
    }

    @Test func anExactMultipleEndsOnAnEmptyPage() async throws {
        let all = Array(foundations[0..<4])
        let transport = FakeTransport([(200, try page(Array(all[0..<2]))), (200, try page(Array(all[2..<4]))), (200, try page([]))])
        let source = SupabaseCatalogueSource(projectURL: project, apiKey: "k", transport: transport, pageSize: 2)
        #expect(try await source.download(category: .foundationConcealer, market: .canada).products.count == 4)
        #expect(transport.requests.count == 3)
    }

    @Test func refusesACatalogueThatMightBeCutShort() async throws {
        let full = try page(Array(foundations[0..<2]))
        let transport = FakeTransport([(200, full), (200, full), (200, full)])
        let source = SupabaseCatalogueSource(projectURL: project, apiKey: "k", transport: transport, pageSize: 2, maxPages: 2)
        await #expect(throws: CatalogueError.tooManyPages) {
            try await source.download(category: .foundationConcealer, market: .canada)
        }
    }

    @Test func httpErrorsAndBadBodiesThrow() async throws {
        let unauthorised = SupabaseCatalogueSource(projectURL: project, apiKey: "k", transport: FakeTransport([(401, Data())]))
        await #expect(throws: CatalogueError.http(status: 401)) {
            try await unauthorised.download(category: .lips, market: .canada)
        }
        let garbled = SupabaseCatalogueSource(projectURL: project, apiKey: "k", transport: FakeTransport([(200, Data("{}".utf8))]))
        await #expect(throws: CatalogueError.self) { try await garbled.download(category: .lips, market: .canada) }
    }

    @Test func unreadableRowsAreCountedNotFatal() async throws {
        var rows = try JSONSerialization.jsonObject(with: page(Array(foundations[0..<2]))) as! [[String: Any]]
        rows[1]["category"] = "nails"
        let source = SupabaseCatalogueSource(
            projectURL: project, apiKey: "k",
            transport: FakeTransport([(200, try JSONSerialization.data(withJSONObject: rows))]), pageSize: 5)
        let download = try await source.download(category: .foundationConcealer, market: .canada)
        #expect(download.products.count == 1 && download.skippedRows == 1)
    }

    @Test func theFakeSourceFiltersLikeTheRealOne() async throws {
        let download = try await FakeCatalogueSource().download(category: .foundationConcealer, market: .canada)
        #expect(!download.products.isEmpty)
        #expect(download.products.allSatisfy { $0.category == .foundationConcealer && $0.offer(in: .canada) != nil && !$0.stale })
        #expect(!download.products.contains { $0.id == "sample-beauty/retired-foundation" })
        let lips = try await FakeCatalogueSource().download(category: .lips, market: .canada)
        #expect(!lips.products.flatMap(\.shades).contains { $0.stale })
    }
}

/// Counts downloads; fails when told to.
actor CountingSource: CatalogueSource {
    var downloads = 0
    var failing = false
    var delay: Duration = .zero
    let products: [CatalogueProduct]

    init(products: [CatalogueProduct] = RecsSamples.catalogue) { self.products = products }

    func setFailing(_ value: Bool) { failing = value }
    func setDelay(_ value: Duration) { delay = value }

    func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
        downloads += 1
        if delay > .zero { try await Task.sleep(for: delay) }
        if failing { throw CatalogueError.http(status: 503) }
        return try await FakeCatalogueSource(products: products).download(category: category, market: market)
    }
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date) { current = start }
    var now: Date { lock.withLock { current } }
    func advance(by seconds: TimeInterval) { lock.withLock { current += seconds } }
}

@Suite struct CatalogueRepositoryTests {
    func setup() throws -> (CatalogueRepository, CountingSource, CatalogueStore, Clock, URL) {
        let dir = try temporaryDirectory()
        let source = CountingSource()
        let store = CatalogueStore(directory: dir)
        let clock = Clock(testDate)
        let repo = CatalogueRepository(source: source, store: store, maxAge: 3600, now: { clock.now })
        return (repo, source, store, clock, dir)
    }

    @Test func downloadsOnceThenServesTheStoredCopyWhileFresh() async throws {
        let (repo, source, store, clock, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try await repo.catalogue(for: .lips, market: .canada)
        #expect(!first.products.isEmpty && !first.isStale && first.problems.isEmpty)
        #expect(try store.load(category: .lips, market: .canada)?.products == first.products)
        clock.advance(by: 1800)
        let second = try await repo.catalogue(for: .lips, market: .canada)
        #expect(second.products == first.products && second.downloadedAt == testDate)
        #expect(await source.downloads == 1)
    }

    @Test func downloadsAgainOnceOlderThanMaxAge() async throws {
        let (repo, source, _, clock, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try await repo.catalogue(for: .lips, market: .canada)
        clock.advance(by: 3601)
        let later = try await repo.catalogue(for: .lips, market: .canada)
        #expect(await source.downloads == 2)
        #expect(later.downloadedAt == testDate + 3601)
    }

    @Test func aFailedDownloadFallsBackToTheStoredCopyMarkedStale() async throws {
        let (repo, source, _, clock, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fresh = try await repo.catalogue(for: .lips, market: .canada)
        clock.advance(by: 7200)
        await source.setFailing(true)
        let stale = try await repo.catalogue(for: .lips, market: .canada)
        #expect(stale.isStale)
        #expect(stale.products == fresh.products)
        #expect(stale.problems.contains { $0.contains("download failed") && $0.contains("503") })
    }

    @Test func withNothingStoredAFailedDownloadThrows() async throws {
        let (repo, source, _, _, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        await source.setFailing(true)
        await #expect(throws: CatalogueError.self) { try await repo.catalogue(for: .lips, market: .canada) }
    }

    @Test func anUnreadableStoredFileIsReportedAndReplaced() async throws {
        let (repo, _, store, _, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("garbage".utf8).write(to: store.fileURL(category: .lips, market: .canada))
        let snapshot = try await repo.catalogue(for: .lips, market: .canada)
        #expect(!snapshot.products.isEmpty)
        #expect(snapshot.problems.contains { $0.contains("unreadable") })
        #expect(try store.load(category: .lips, market: .canada) != nil)
    }

    @Test func aDownloadTimeInTheFutureCountsAsStale() async throws {
        let (repo, source, store, _, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        try store.save(StoredCatalogue(category: .lips, market: .canada, downloadedAt: testDate + 86400, products: []))
        _ = try await repo.catalogue(for: .lips, market: .canada)
        #expect(await source.downloads == 1)
    }

    @Test func refreshDownloadsWhateverTheAge() async throws {
        let (repo, source, _, _, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try await repo.catalogue(for: .lips, market: .canada)
        _ = try await repo.refresh(category: .lips, market: .canada)
        #expect(await source.downloads == 2)
    }

    @Test func simultaneousRequestsShareOneDownload() async throws {
        let (repo, source, _, _, dir) = try setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        await source.setDelay(.milliseconds(100))
        async let a = repo.catalogue(for: .lips, market: .canada)
        async let b = repo.catalogue(for: .lips, market: .canada)
        let (x, y) = try await (a, b)
        #expect(x.products == y.products)
        #expect(await source.downloads == 1)
    }
}
