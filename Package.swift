// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IPhoneImport",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ImportCore"),
        .executableTarget(name: "IPhoneImport", dependencies: ["ImportCore"]),
        .executableTarget(name: "import-cli", dependencies: ["ImportCore"], path: "Sources/ImportCLI"),
        .testTarget(name: "ImportCoreTests", dependencies: ["ImportCore"]),
    ]
)
