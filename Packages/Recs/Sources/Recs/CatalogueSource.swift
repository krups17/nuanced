import Foundation

/// One category's catalogue for one market, as downloaded.
public struct CatalogueDownload: Sendable, Equatable {
    public var products: [CatalogueProduct]
    /// Rows this build couldn't read (an unknown category, a missing field), left out rather than failing.
    public var skippedRows: Int

    public init(products: [CatalogueProduct], skippedRows: Int = 0) {
        self.products = products
        self.skippedRows = skippedRows
    }
}

public enum CatalogueError: Error, Equatable, Sendable {
    case http(status: Int)
    case notHTTP
    /// More pages than `maxPages`: refused rather than keeping a catalogue that might be cut short.
    case tooManyPages
    case undecodable(String)
    /// Nothing stored and the download failed.
    case unavailable(String)
}

/// Where the catalogue comes from. `SupabaseCatalogueSource` in the app; `FakeCatalogueSource` in tests
/// and previews.
public protocol CatalogueSource: Sendable {
    func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload
}

/// Sends one HTTP request. `URLSession` conforms; tests pass a fake.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPTransport {
    public func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request)
    }
}

/// Reads the catalogue tables through the project's REST API with the public (anon or publishable) key.
/// Row-level security makes them read-only to that key; nothing personal is sent or read.
public struct SupabaseCatalogueSource: CatalogueSource {
    public var projectURL: URL
    public var apiKey: String
    public var transport: any HTTPTransport
    public var pageSize: Int
    public var maxPages: Int

    /// - Parameters:
    ///   - projectURL: e.g. `https://<project-ref>.supabase.co`.
    ///   - apiKey: the project's anon key or publishable key (`sb_publishable_…`). Never the service role key.
    public init(
        projectURL: URL, apiKey: String, transport: any HTTPTransport = URLSession.shared, pageSize: Int = 200,
        maxPages: Int = 50
    ) {
        self.projectURL = projectURL
        self.apiKey = apiKey
        self.transport = transport
        self.pageSize = pageSize
        self.maxPages = maxPages
    }

    public func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
        var products: [CatalogueProduct] = []
        var skipped = 0
        for page in 0..<maxPages {
            let (data, response) = try await transport.send(request(category: category, market: market, offset: page * pageSize))
            guard let http = response as? HTTPURLResponse else { throw CatalogueError.notHTTP }
            guard http.statusCode == 200 else { throw CatalogueError.http(status: http.statusCode) }
            let decoded: LossyProductPage
            do {
                decoded = try CatalogueJSON.decoder().decode(LossyProductPage.self, from: data)
            } catch {
                throw CatalogueError.undecodable(String(describing: error))
            }
            products += decoded.products
            skipped += decoded.skipped
            if decoded.products.count + decoded.skipped < pageSize {
                return CatalogueDownload(products: products, skippedRows: skipped)
            }
        }
        throw CatalogueError.tooManyPages
    }

    /// One page: products of the category sold in the market, with their shades, leaving out stale rows.
    /// Ordered by id so pages don't overlap.
    func request(category: MakeupCategory, market: Market, offset: Int) -> URLRequest {
        var components = URLComponents(
            url: projectURL.appending(path: "rest/v1/catalogue_products"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*,shades:catalogue_shades(*)"),
            URLQueryItem(name: "category", value: "eq.\(category.rawValue)"),
            URLQueryItem(name: "markets", value: "cs.{\(market.rawValue)}"),
            URLQueryItem(name: "stale", value: "is.false"),
            URLQueryItem(name: "shades.stale", value: "is.false"),
            URLQueryItem(name: "order", value: "id.asc"),
            URLQueryItem(name: "shades.order", value: "id.asc"),
            URLQueryItem(name: "limit", value: String(pageSize)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        var request = URLRequest(url: components.url!)
        // The same two headers supabase-js 2.120 sends to the REST API with no signed-in user, for legacy
        // and new-format (`sb_publishable_…`) keys alike. (It drops the bearer only for Edge Function calls.)
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

/// Returns a fixed catalogue (by default the sample one), for previews and tests.
public struct FakeCatalogueSource: CatalogueSource {
    public var products: [CatalogueProduct]

    public init(products: [CatalogueProduct] = RecsSamples.catalogue) {
        self.products = products
    }

    /// Filters as the real download does.
    public func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
        let kept = products.filter { $0.category == category && $0.offer(in: market) != nil && !$0.stale }
        return CatalogueDownload(products: kept.map { product in
            var p = product
            p.shades = p.shades.filter { !$0.stale }
            return p
        })
    }
}
