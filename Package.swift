// swift-tools-version: 6.2
import PackageDescription

// The app itself is built by Externity.xcodeproj, which compiles Core/ directly.
// This package exists so the core can be tested without launching the app.
let package = Package(
    name: "ExternityCore",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "ExternityCore", path: "Core"),
        .testTarget(name: "ExternityCoreTests", dependencies: ["ExternityCore"], path: "CoreTests"),
    ]
)
