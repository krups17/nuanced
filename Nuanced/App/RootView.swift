import SwiftUI

struct RootView: View {
    @State private var model = AppModel()

    init() {
        Theme.applyAppearance()
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            home
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .scan:
                        ScanScreen(model: model)
                    case .results:
                        if let outcome = model.latestOutcome {
                            ResultsView(outcome: outcome, onScanAgain: model.scanAgain, onContinue: model.startJourney)
                        }
                    case .profile, .draping, .noticed, .touch, .ownWords, .portrait:
                        if let journey = model.journey {
                            journeyScreen(route, journey)
                        }
                    case .recommendations:
                        if let profile = model.profile {
                            RecommendationsScreen(profile: profile)
                        }
                    }
                }
        }
        #if DEBUG
        .task { await DebugLaunch.apply(to: model) }
        #endif
    }

    /// A returning person opens to their profile; a new one to the welcome screen.
    @ViewBuilder
    private var home: some View {
        if let profile = model.profile {
            // Draping needs a fresh photo, so draping again starts with a scan.
            ProfileHomeView(
                model: model, profile: profile,
                onOpenRecommendations: { model.go(to: .recommendations) },
                onStartDraping: model.begin
            )
        } else {
            WelcomeView(onStart: model.begin)
        }
    }

    @ViewBuilder
    private func journeyScreen(_ route: Route, _ journey: JourneyModel) -> some View {
        switch route {
        case .profile:
            ProfileView(journey: journey, onNext: model.continueAfterDepth, onRetake: model.scanAgain)
        case .draping:
            if let profile = journey.profile {
                DrapingExperience(
                    photo: journey.outcome.image, scan: journey.outcome.result, profile: profile,
                    confirmedDepth: journey.state.depth?.level,
                    savesToProfile: model.profile != nil
                ) { result in
                    model.finishDraping(ColourAnalysisRecord(result))
                }
            }
        case .noticed:
            NoticedView(journey: journey) { model.go(to: .touch) }
        case .touch:
            TouchAreasView(journey: journey) { model.go(to: .ownWords) }
        case .ownWords:
            OwnWordsView(journey: journey) { model.go(to: .portrait) }
        case .portrait:
            PortraitView(journey: journey, model: model)
        case .scan, .results, .recommendations:
            EmptyView()
        }
    }
}
