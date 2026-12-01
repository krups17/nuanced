// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Recs",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Recs", targets: ["Recs"]),
    ],
    dependencies: [
        // For LabColor only; FaceScan isn't modified from here.
        .package(path: "../FaceScan"),
    ],
    targets: [
        .target(
            name: "Recs",
            dependencies: [.product(name: "FaceScan", package: "FaceScan")],
            resources: [.copy("Resources/sample-response.json")]
        ),
        .testTarget(
            name: "RecsTests",
            dependencies: ["Recs"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
