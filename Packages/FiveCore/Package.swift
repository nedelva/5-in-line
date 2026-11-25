// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FiveCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FiveCore", targets: ["FiveCore"]),
    ],
    targets: [
        .target(name: "FiveCore"),
        .testTarget(name: "FiveCoreTests", dependencies: ["FiveCore"]),
    ]
)
