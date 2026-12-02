import CoreGraphics
import FaceScan
import Foundation
import os
import UIKit

/// Saving and editing the person's profile.
extension AppModel {
    private var profileLogger: Logger { Logger(subsystem: AppInfo.subsystem, category: "profile") }

    func loadProfile() {
        guard let store else { return }
        do {
            profile = try store.load()
            avatar = profile?.keepsPhoto == true ? store.loadPhoto().flatMap { try? PhotoLoader.decode($0) } : nil
            storeError = nil
        } catch {
            profileLogger.error("Profile didn't load: \(String(describing: error), privacy: .public)")
            storeError = "Your profile couldn't be opened. It's still on this phone; try again later."
        }
    }

    /// The finished journey into the profile: a new one, or an update to theirs.
    /// - Returns: `false` when a depth conflict needs answering first (see `pendingDepth`). A failed
    ///   write sets `storeError`.
    @discardableResult
    func saveJourney(nickname: String, keepPhoto: Bool, now: Date = .now) -> Bool {
        guard let journey else { return false }
        let answers = JourneyAnswers(
            scan: ScanRecord(date: now, result: journey.outcome.result, colourProfile: journey.profile),
            depth: journey.state.depth,
            undertoneAgreed: journey.state.undertoneAgreed,
            nuances: journey.state.nuances,
            ownWords: journey.state.trimmedOwnWords,
            colourAnalysis: journey.colourAnalysis,
            replacesOwnWords: journey.state.editsSavedWords
        )
        let photo = keepPhoto ? Self.avatarJPEG(from: journey.outcome) : nil
        if profile == nil, let store, store.hasProfile {
            // It failed to load at launch. Try again (it may have been a passing error); if it still
            // can't be read, move it aside so the new profile never overwrites it.
            loadProfile()
            if profile == nil {
                do {
                    try store.setAsideUnreadable()
                } catch {
                    profileLogger.error("Unreadable profile wasn't moved: \(String(describing: error), privacy: .public)")
                    storeError = "Your profile couldn't be saved. Please try again."
                    return true
                }
            }
        }
        guard let existing = profile else {
            let created = PersonalProfile.create(from: answers, nickname: nickname, keepsPhoto: photo != nil, now: now)
            if persist(created, photo: photo) { avatarSource = journey.outcome }
            return true
        }
        var (updated, conflict) = existing.updated(with: answers, now: now)
        if photo != nil { updated.keepsPhoto = true }
        if let conflict {
            pendingProfile = updated
            pendingDepth = conflict
            pendingPhoto = photo
            return false
        }
        if persist(updated, photo: photo) { avatarSource = journey.outcome }
        return true
    }

    /// Their answer to "use the new depth?".
    func resolvePendingDepth(replace: Bool) {
        guard var updated = pendingProfile, let depth = pendingDepth else { return }
        updated.resolveDepth(depth, replace: replace)
        let photo = pendingPhoto
        pendingProfile = nil
        pendingDepth = nil
        pendingPhoto = nil
        let outcome = journey?.outcome
        if persist(updated, photo: photo) { avatarSource = outcome }
    }

    /// Draping again from the profile home: the new season replaces the old one.
    func saveColourAnalysis(_ analysis: ColourAnalysisRecord) {
        updateProfile { $0.colourAnalysis = analysis }
    }

    /// Edits from the profile screen; the photo is left as it is.
    func updateProfile(_ change: (inout PersonalProfile) -> Void) {
        guard var updated = profile else { return }
        change(&updated)
        updated.updatedAt = .now
        persist(updated, photo: nil, showsSaved: false)
    }

    /// The "Make it mine" sheet, saved in one write. Turning the photo off deletes it; turning it on
    /// keeps the photo from the scan saved this session.
    func customise(nickname: String, appearance: ProfileAppearance, usePhoto: Bool) {
        guard var updated = profile else { return }
        var photo: Data?
        if usePhoto && !updated.keepsPhoto {
            photo = avatarSource.flatMap(Self.avatarJPEG)
        }
        updated.keepsPhoto = usePhoto && (updated.keepsPhoto || photo != nil)
        updated.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.appearance = appearance
        updated.updatedAt = .now
        persist(updated, photo: photo, showsSaved: false)
    }

    /// Whether "use my photo" can be offered: a photo is kept, or this session's saved scan has one.
    var canUsePhoto: Bool { profile?.keepsPhoto == true || avatarSource != nil }

    /// The avatar "use my photo" would show, for the live preview.
    func photoPreview() -> CGImage? {
        if let avatar { return avatar }
        return avatarSource.flatMap(Self.avatarJPEG).flatMap { try? PhotoLoader.decode($0) }
    }

    func deleteProfile() {
        do {
            try store?.deleteEverything()
            DrapingProgressStore.deleteEverything()
            profile = nil
            avatar = nil
            storeError = nil
            resetSession()
        } catch {
            profileLogger.error("Profile wasn't deleted: \(String(describing: error), privacy: .public)")
            storeError = "Your profile couldn't be deleted. Please try again."
        }
    }

    /// - Returns: Whether it was written.
    @discardableResult
    private func persist(_ updated: PersonalProfile, photo: Data?, showsSaved: Bool = true) -> Bool {
        guard let store else {
            // Application Support couldn't be opened at launch; never look saved when it isn't.
            storeError = "Your profile couldn't be saved on this phone."
            return false
        }
        do {
            try store.save(updated, photo: photo)
            profile = updated
            if !updated.keepsPhoto {
                avatar = nil
            } else if let photo {
                avatar = try? PhotoLoader.decode(photo)
            }
            storeError = nil
            if showsSaved {
                justSaved = true
                finishJourney()
            }
            return true
        } catch {
            profileLogger.error("Profile wasn't saved: \(String(describing: error), privacy: .public)")
            storeError = "Your profile couldn't be saved. Please try again."
            return false
        }
    }

    /// A square face crop, small enough for an avatar.
    static func avatarJPEG(from outcome: ScanOutcome) -> Data? {
        let result = outcome.result
        let face = result.regions.filter { [.forehead, .chin, .leftCheek, .rightCheek, .upperLip, .lowerLip].contains($0.kind) }
        let crop = MeasuredAreas.crop(
            around: face.map { MeasuredAreas.Outline(region: $0, isExcluded: false) },
            imageSize: CGSize(width: result.imageWidth, height: result.imageHeight), aspect: 1, margin: 0.3
        )
        let scale = CGFloat(outcome.image.width) / max(CGFloat(result.imageWidth), 1)
        let pixels = CGRect(x: crop.minX * scale, y: crop.minY * scale, width: crop.width * scale, height: crop.height * scale).integral
        guard let cropped = outcome.image.cropping(to: pixels) else { return nil }
        let side: CGFloat = 480
        // Pixels, not points: the screen's scale would make it three times the size.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let small = renderer.image { _ in UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
        return small.jpegData(compressionQuality: 0.85)
    }
}
