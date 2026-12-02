import Foundation

/// A downloaded catalogue kept on the device.
public struct StoredCatalogue: Codable, Sendable, Equatable {
    public var category: MakeupCategory
    public var market: Market
    public var downloadedAt: Date
    /// Empty means the download found nothing, which is different from never having downloaded.
    public var products: [CatalogueProduct]

    public init(category: MakeupCategory, market: Market, downloadedAt: Date, products: [CatalogueProduct]) {
        self.category = category
        self.market = market
        self.downloadedAt = downloadedAt
        self.products = products
    }
}

/// One JSON file per category and market in a directory the app chooses (Application Support is a good
/// home: the catalogue can be downloaded again, but matching works offline from it).
public struct CatalogueStore: Sendable {
    public var directory: URL
    /// Bump when `StoredCatalogue`'s format changes; older files are then ignored and downloaded again.
    static let formatVersion = 1

    public init(directory: URL) {
        self.directory = directory
    }

    func fileURL(category: MakeupCategory, market: Market) -> URL {
        directory.appending(path: "catalogue-v\(Self.formatVersion)-\(market.rawValue)-\(category.rawValue).json")
    }

    /// Nil when nothing was stored for this category and market. A file that can't be read throws, so the
    /// caller can report it; `CatalogueRepository` then downloads again.
    public func load(category: MakeupCategory, market: Market) throws -> StoredCatalogue? {
        let url = fileURL(category: category, market: market)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        let stored = try CatalogueJSON.decoder().decode(StoredCatalogue.self, from: Data(contentsOf: url))
        guard stored.category == category, stored.market == market else {
            throw CatalogueError.undecodable("\(url.lastPathComponent) holds another category or market")
        }
        return stored
    }

    /// Replaces what's stored, atomically: a reader sees the old file or the new one, never half of one.
    public func save(_ catalogue: StoredCatalogue) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try CatalogueJSON.encoder().encode(catalogue)
        try data.write(to: fileURL(category: catalogue.category, market: catalogue.market), options: .atomic)
    }
}
