import Foundation

/// A catalogue ready for matching.
public struct CatalogueSnapshot: Sendable, Equatable {
    public var products: [CatalogueProduct]
    public var downloadedAt: Date
    /// Older than the repository's `maxAge` because the download that should have replaced it failed.
    public var isStale: Bool
    /// Rows this build couldn't read in the latest download.
    public var skippedRows: Int
    /// What went wrong along the way (a failed download, an unreadable stored file, a failed save), for logs.
    /// Not for showing to the person.
    public var problems: [String]
}

/// Keeps each category's catalogue on the device and downloads it again once it's older than `maxAge`.
/// Matching itself never touches the network.
public actor CatalogueRepository {
    public let source: any CatalogueSource
    public let store: CatalogueStore
    public let maxAge: TimeInterval
    private let now: @Sendable () -> Date
    private var inFlight: [String: Task<CatalogueDownload, any Error>] = [:]

    /// - Parameter maxAge: the server refreshes every part of the catalogue about once a week, a few parts
    ///   an hour, so three days keeps the phone reasonably current without downloading on every visit.
    public init(
        source: any CatalogueSource, store: CatalogueStore, maxAge: TimeInterval = 3 * 24 * 3600,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.store = store
        self.maxAge = maxAge
        self.now = now
    }

    /// The stored catalogue while it's fresh; otherwise a new download, which is then stored. If the download
    /// fails, the stored catalogue comes back marked stale; with nothing usable stored, this throws
    /// `CatalogueError.unavailable`.
    public func catalogue(for category: MakeupCategory, market: Market) async throws -> CatalogueSnapshot {
        var problems: [String] = []
        var stored: StoredCatalogue?
        do {
            stored = try store.load(category: category, market: market)
        } catch {
            problems.append("stored catalogue unreadable: \(error)")
        }
        if let stored, isFresh(stored) {
            return CatalogueSnapshot(
                products: stored.products, downloadedAt: stored.downloadedAt, isStale: false, skippedRows: 0,
                problems: problems)
        }
        do {
            return try await downloadAndStore(category: category, market: market, problems: problems)
        } catch {
            problems.append("download failed: \(error)")
            guard let stored else { throw CatalogueError.unavailable(problems.joined(separator: "; ")) }
            return CatalogueSnapshot(
                products: stored.products, downloadedAt: stored.downloadedAt, isStale: true, skippedRows: 0,
                problems: problems)
        }
    }

    /// Downloads now, whatever the stored catalogue's age (for pull-to-refresh). Throws if the download fails.
    public func refresh(category: MakeupCategory, market: Market) async throws -> CatalogueSnapshot {
        try await downloadAndStore(category: category, market: market, problems: [])
    }

    private func isFresh(_ stored: StoredCatalogue) -> Bool {
        let age = now().timeIntervalSince(stored.downloadedAt)
        // A download time in the future (the clock moved back) counts as stale, or it might never refresh.
        return age >= 0 && age < maxAge
    }

    private func downloadAndStore(
        category: MakeupCategory, market: Market, problems: [String]
    ) async throws -> CatalogueSnapshot {
        let download = try await sharedDownload(category: category, market: market)
        let catalogue = StoredCatalogue(
            category: category, market: market, downloadedAt: now(), products: download.products)
        var problems = problems
        do {
            try store.save(catalogue)
        } catch {
            problems.append("couldn't store the catalogue: \(error)")
        }
        return CatalogueSnapshot(
            products: catalogue.products, downloadedAt: catalogue.downloadedAt, isStale: false,
            skippedRows: download.skippedRows, problems: problems)
    }

    /// Callers asking for the same catalogue at once share one download.
    private func sharedDownload(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
        let key = "\(market.rawValue)/\(category.rawValue)"
        if let running = inFlight[key] { return try await running.value }
        let source = self.source
        let task = Task { try await source.download(category: category, market: market) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }
}
