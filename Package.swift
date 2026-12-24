// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "activityd",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CollectorCore"),
        .executableTarget(name: "collector", dependencies: ["CollectorCore"]),
        .testTarget(name: "CollectorCoreTests", dependencies: ["CollectorCore"]),
    ]
)
