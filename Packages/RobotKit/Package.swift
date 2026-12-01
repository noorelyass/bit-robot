// swift-tools-version: 5.9
import PackageDescription

// RobotKit holds everything that doesn't need AppKit: sprite data, palettes,
// geometry, and (in later phases) the parser, streaks, rollover and sync rules.
// Keeping it UI-free means `swift test` runs fast without launching the app.
let package = Package(
    name: "RobotKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RobotKit", targets: ["RobotKit"]),
    ],
    targets: [
        .target(name: "RobotKit", resources: [.process("Resources")]),
        .testTarget(name: "RobotKitTests", dependencies: ["RobotKit"]),
    ]
)
