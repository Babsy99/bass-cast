// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BassCastCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BassCastCore", targets: ["BassCastCore"]),
        .executable(name: "bc-replay", targets: ["BassCastReplay"]),
    ],
    targets: [
        .target(name: "BassCastCore"),
        .executableTarget(name: "BassCastReplay", dependencies: ["BassCastCore"]),
        .testTarget(name: "BassCastCoreTests", dependencies: ["BassCastCore"]),
    ]
)
