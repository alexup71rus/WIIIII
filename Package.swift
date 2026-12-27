// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WIIIII",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PurismCore"),
        .executableTarget(name: "WIIIII", dependencies: ["PurismCore"], resources: [.copy("Resources")]),
        .testTarget(name: "WIIIIITests", dependencies: ["WIIIII"])
    ]
)
