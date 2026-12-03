// swift-tools-version:5.9
import PackageDescription

// The Apple Watch app's model: what the phone publishes and how the watch
// counts down from it. Foundation only, so it tests with `swift test`.
let package = Package(
    name: "OpenHIITWatchCore",
    platforms: [.watchOS(.v10), .iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "OpenHIITWatchCore", targets: ["OpenHIITWatchCore"]),
    ],
    targets: [
        .target(name: "OpenHIITWatchCore"),
        .testTarget(name: "OpenHIITWatchCoreTests", dependencies: ["OpenHIITWatchCore"]),
    ]
)
