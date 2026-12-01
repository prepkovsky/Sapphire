// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SapphireKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SapphireCore", targets: ["SapphireCore"]),
        .library(name: "NowPlayingKit", targets: ["NowPlayingKit"]),
        .library(name: "SkyLightBridge", targets: ["SkyLightBridge"]),
    ],
    targets: [
        .target(name: "SapphireCore"),
        .target(name: "NowPlayingKit"),
        .target(name: "SkyLightBridge"),
        .testTarget(name: "SapphireCoreTests", dependencies: ["SapphireCore"]),
        .testTarget(name: "NowPlayingKitTests", dependencies: ["NowPlayingKit"]),
    ]
)
