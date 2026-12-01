import SwiftUI

struct RootView: View {
    @State private var model = AppModel()

    var body: some View {
        NavigationStack(path: $model.path) {
            WelcomeView(onStart: model.begin)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .scan:
                        ScanScreen(model: model)
                    case .results:
                        if let outcome = model.latestOutcome {
                            ResultsView(outcome: outcome, onScanAgain: model.scanAgain)
                        }
                    }
                }
        }
        #if DEBUG
        .task { DebugLaunch.apply(to: model) }
        #endif
    }
}
