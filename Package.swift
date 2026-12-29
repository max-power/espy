// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ESPy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ESPyCore"),
        .executableTarget(name: "ESPy", dependencies: ["ESPyCore"]),
        // The MCP server for coding agents; it ships inside the app.
        .executableTarget(name: "espy-mcp", dependencies: ["ESPyCore"]),
        .testTarget(name: "ESPyCoreTests", dependencies: ["ESPyCore"]),
    ]
)
