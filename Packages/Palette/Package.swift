// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Palette",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Palette", targets: ["Palette"]),
    ],
    dependencies: [
        // LabColor from FaceScan and the person's profile from ToneProfile; neither is modified from here.
        .package(path: "../FaceScan"),
        .package(path: "../ToneProfile"),
    ],
    targets: [
        .target(
            name: "Palette",
            dependencies: [
                .product(name: "FaceScan", package: "FaceScan"),
                .product(name: "ToneProfile", package: "ToneProfile"),
            ],
            // Season definitions, optional palette colours and decision parameters.
            resources: [.copy("Resources/seasons.json")]
        ),
        .testTarget(
            name: "PaletteTests",
            dependencies: [
                "Palette",
                .product(name: "FaceScan", package: "FaceScan"),
                .product(name: "ToneProfile", package: "ToneProfile"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
