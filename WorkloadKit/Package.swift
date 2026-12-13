// swift-tools-version:5.9
// Shared model and aggregation logic for the collector daemon, the menu bar app and the widgets.
// Everything in here is plain Foundation so the tests also run on Linux (see .github/workflows/build.yml).
import PackageDescription

let package = Package(
    name: "WorkloadKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WorkloadKit", targets: ["WorkloadKit"]),
    ],
    targets: [
        .target(name: "WorkloadKit"),
        .testTarget(name: "WorkloadKitTests", dependencies: ["WorkloadKit"]),
    ]
)
