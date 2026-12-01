// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToneProfile",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ToneProfile", targets: ["ToneProfile"]),
    ],
    dependencies: [
        .package(path: "../FaceScan"),
    ],
    targets: [
        .target(
            name: "ToneProfile",
            dependencies: [.product(name: "FaceScan", package: "FaceScan")]
        ),
        .testTarget(
            name: "ToneProfileTests",
            dependencies: ["ToneProfile", .product(name: "FaceScan", package: "FaceScan")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
