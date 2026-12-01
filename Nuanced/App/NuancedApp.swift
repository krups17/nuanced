import SwiftUI

@main
struct NuancedApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// The app's name and bundle id live in the project's build settings (`APP_DISPLAY_NAME`,
/// `PRODUCT_BUNDLE_IDENTIFIER`); code reads them from the bundle rather than repeating them.
nonisolated enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Nuanced"
    /// For loggers and queue labels.
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.krups17.nuanced"
}
