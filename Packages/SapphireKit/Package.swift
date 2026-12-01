// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SapphireKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SapphireCore", targets: ["SapphireCore"]),
        .library(name: "NowPlayingKit", targets: ["NowPlayingKit"]),
        .library(name: "SkyLightBridge", targets: ["SkyLightBridge"]),
        .library(name: "SapphireWidgets", targets: ["SapphireWidgets"]),
    ],
    targets: [
        .target(name: "SapphireCore"),
        .target(name: "NowPlayingKit"),
        .target(name: "SkyLightBridge"),
        .target(name: "SapphireWidgets", dependencies: ["SapphireCore", "NowPlayingKit"]),
        .testTarget(name: "SapphireCoreTests", dependencies: ["SapphireCore"]),
        .testTarget(name: "NowPlayingKitTests", dependencies: ["NowPlayingKit"]),
        .testTarget(name: "SapphireWidgetsTests", dependencies: ["SapphireWidgets"]),
    ]
)
