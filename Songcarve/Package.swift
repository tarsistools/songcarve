// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Songcarve",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Songcarve", targets: ["Songcarve"]),
        .executable(name: "songcarve-cli", targets: ["songcarve-cli"]),
        .library(name: "SongcarveCore", targets: ["SongcarveCore"]),
    ],
    targets: [
        .target(name: "SongcarveCore", path: "Sources/SongcarveCore"),
        .binaryTarget(name: "Sparkle", path: "Vendor/Sparkle.xcframework"),
        .executableTarget(name: "Songcarve", dependencies: ["SongcarveCore", "Sparkle"], path: "Sources/Songcarve"),
        .executableTarget(name: "songcarve-cli", dependencies: ["SongcarveCore"], path: "Sources/songcarve-cli"),
    ],
    swiftLanguageVersions: [.v5]
)
