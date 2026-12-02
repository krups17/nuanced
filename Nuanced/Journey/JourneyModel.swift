import Accessibility
import FaceScan
import Foundation
import ToneProfile

/// The steps after the results screen, for one scan.
@Observable
final class JourneyModel {
    let outcome: ScanOutcome
    /// `nil` with `profileFailure` set when no profile could be built (a black-and-white photo, no skin).
    let profile: PersonalColorProfile?
    let profileFailure: (title: String, message: String)?
    let reading: ProfileReading?
    var state: JourneyState
    /// Their season and palette, once draping has finished.
    var colourAnalysis: ColourAnalysisRecord?
    /// The latest acknowledgement, shown briefly so every answer visibly does something.
    private(set) var toast: String?

    @ObservationIgnored private var toastTask: Task<Void, Never>?

    /// - Parameter saved: Their saved profile when this is a rescan, so earlier answers are shown, not lost.
    init(outcome: ScanOutcome, continuing saved: PersonalProfile? = nil) {
        self.outcome = outcome
        do {
            let profile = try ToneProfiler().profile(outcome.result)
            self.profile = profile
            reading = ProfileWording.reading(profile)
            profileFailure = nil
        } catch {
            profile = nil
            reading = nil
            profileFailure = ProfileWording.failure(error, issues: outcome.result.issues)
        }
        state = JourneyState(noticed: NoticedItems.make(result: outcome.result, profile: profile), continuing: saved)
    }

    /// The depth to show: the confirmed one once answered, the photo's otherwise.
    var depth: DepthLevel? { state.depth?.level ?? reading?.depth }

    func confirmDepth(_ choice: DepthChoice) {
        guard let reading else { return }
        let confirmation = ProfileWording.confirm(choice, for: reading)
        state.depth = confirmation
        show(ProfileWording.depthAcknowledgement(confirmation, from: reading))
    }

    func setUndertone(agreed: Bool) {
        state.answerUndertone(agreed: agreed)
        show(agreed ? "Noted. Recommendations will use this undertone." : "Thanks. We won't use this undertone; you can tell us more next.")
    }

    func answerNoticed(agrees: Bool) {
        if let line = state.steps.answer(agrees: agrees) { show(line) }
    }

    func skipNoticed() {
        state.steps.skipRest()
    }

    /// - Returns: The acknowledgement when chosen, for showing in place.
    @discardableResult
    func toggle(_ option: NuanceOption) -> String? {
        state.toggle(option)
    }

    private func show(_ line: String) {
        toast = line
        AccessibilityNotification.Announcement(line).post()
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
