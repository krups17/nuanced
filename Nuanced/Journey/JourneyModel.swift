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
    /// The latest acknowledgement, shown briefly so every answer visibly does something.
    private(set) var toast: String?

    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init(outcome: ScanOutcome) {
        self.outcome = outcome
        do {
            let profile = try ToneProfiler().profile(outcome.result)
            self.profile = profile
            reading = ProfileWording.reading(profile)
            profileFailure = nil
        } catch {
            profile = nil
            reading = nil
            profileFailure = ProfileWording.failure(error)
        }
        state = JourneyState(observations: Observations.make(result: outcome.result, profile: profile))
    }

    /// The depth to show: the confirmed one once answered, the photo's otherwise.
    var depth: DepthLevel? { state.depth?.level ?? reading?.depth }

    func confirmDepth(_ choice: DepthChoice) {
        guard let reading else { return }
        let confirmation = ProfileWording.confirm(choice, for: reading)
        state.depth = confirmation
        show(ProfileWording.depthAcknowledgement(confirmation))
    }

    func setUndertone(agreed: Bool) {
        state.undertoneAgreed = agreed
        show(agreed ? "Noted. Recommendations will use this undertone." : "Thanks. We won't use this undertone; you can tell us more next.")
    }

    func answerObservation(agrees: Bool) {
        if let line = state.steps.answer(agrees: agrees) { show(line) }
    }

    func skipObservations() {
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
