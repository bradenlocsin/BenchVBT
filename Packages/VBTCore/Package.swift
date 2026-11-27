// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VBTCore",
    platforms: [.watchOS("26.0"), .iOS("26.0"), .macOS("14.0")],
    products: [
        .library(name: "VBTCore", targets: ["VBTCore"]),
    ],
    targets: [
        .target(name: "VBTCore"),
        .executableTarget(name: "vbt-replay", dependencies: ["VBTCore"]),
        .testTarget(name: "VBTCoreTests", dependencies: ["VBTCore"], resources: [.copy("Fixtures")]),
    ]
)
