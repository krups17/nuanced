import Foundation

/// Reads and writes the profile on this phone, in Application Support/Profile. The folder is left out of
/// iCloud and computer backups, so the profile won't restore to a new phone. Files are written
/// atomically with complete-unless-open protection, and the face photo exists only while the person
/// keeps it as their avatar.
nonisolated struct ProfileStore: Sendable {
    let directory: URL

    var profileURL: URL { directory.appending(path: "profile.json") }
    var photoURL: URL { directory.appending(path: "avatar.jpg") }
    /// Where a profile that couldn't be read is moved before a new one is saved, so it's never
    /// overwritten. Removed with everything else.
    var unreadableURL: URL { directory.appending(path: "profile-unreadable.json") }

    var hasProfile: Bool { FileManager.default.fileExists(atPath: profileURL.path(percentEncoded: false)) }

    static func standard() throws -> ProfileStore {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return ProfileStore(directory: support.appending(path: "Profile", directoryHint: .isDirectory))
    }

    /// `nil` when there's no profile yet.
    func load() throws -> PersonalProfile? {
        guard hasProfile else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PersonalProfile.self, from: Data(contentsOf: profileURL))
    }

    /// - Parameter photo: JPEG data to keep as the avatar. Written only when `profile.keepsPhoto`;
    ///   `nil` leaves an existing kept photo as it is. When the photo isn't kept, any stored one is
    ///   deleted.
    func save(_ profile: PersonalProfile, photo: Data? = nil) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Set on every save: deleting everything removes the folder, and the setting with it.
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(profile).write(to: profileURL, options: [.atomic, .completeFileProtectionUnlessOpen])

        if profile.keepsPhoto {
            try photo?.write(to: photoURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        } else if FileManager.default.fileExists(atPath: photoURL.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: photoURL)
        }
    }

    /// Moves an unreadable profile aside, replacing any set aside before.
    func setAsideUnreadable() throws {
        guard hasProfile else { return }
        if FileManager.default.fileExists(atPath: unreadableURL.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: unreadableURL)
        }
        try FileManager.default.moveItem(at: profileURL, to: unreadableURL)
    }

    func loadPhoto() -> Data? {
        try? Data(contentsOf: photoURL)
    }

    /// Removes the profile, the photo and the folder holding them.
    func deleteEverything() throws {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: directory)
    }
}
