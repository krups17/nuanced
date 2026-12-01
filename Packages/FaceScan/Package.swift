// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FaceScan",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FaceScan", targets: ["FaceScan"]),
        .executable(name: "facescan", targets: ["FaceScanCLI"]),
    ],
    targets: [
        .target(name: "FaceScan"),
        // Not "facescan": macOS file systems are usually case-insensitive, so it would clash with FaceScan.
        .executableTarget(name: "FaceScanCLI", dependencies: ["FaceScan"]),
        .testTarget(
            name: "FaceScanTests",
            dependencies: ["FaceScan"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
