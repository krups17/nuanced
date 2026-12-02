// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Recs",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Recs", targets: ["Recs"]),
    ],
    dependencies: [
        // LabColor from FaceScan and the person's profile from ToneProfile; neither is modified from here.
        .package(path: "../FaceScan"),
        .package(path: "../ToneProfile"),
    ],
    targets: [
        .target(
            name: "Recs",
            dependencies: [
                .product(name: "FaceScan", package: "FaceScan"),
                .product(name: "ToneProfile", package: "ToneProfile"),
            ],
            resources: [.copy("Resources/sample-catalogue.json")]
        ),
        .testTarget(
            name: "RecsTests",
            dependencies: [
                "Recs",
                .product(name: "FaceScan", package: "FaceScan"),
                .product(name: "ToneProfile", package: "ToneProfile"),
            ],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
