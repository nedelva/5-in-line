// swift-tools-version: 6.0
import PackageDescription

/// Renders App Store artwork (icon, header, search results, framed screenshots).
/// Usage: see Marketing/README.md
let package = Package(
    name: "Marketing",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../Packages/FiveCore")],
    targets: [
        .executableTarget(name: "MakeAssets", dependencies: ["FiveCore"]),
    ]
)
