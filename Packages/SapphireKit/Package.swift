// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SapphireKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SapphireCore", targets: ["SapphireCore"]),
        .library(name: "NowPlayingKit", targets: ["NowPlayingKit"]),
    ],
    targets: [
        .target(name: "SapphireCore"),
        .target(name: "NowPlayingKit"),
        .testTarget(name: "NowPlayingKitTests", dependencies: ["NowPlayingKit"]),
    ]
)
