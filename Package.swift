// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ESPBench",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BenchCore"),
        .executableTarget(name: "ESPBench", dependencies: ["BenchCore"]),
        .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore"]),
    ]
)
