// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchPeek",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "NotchPeek", path: "Sources/NotchPeek")
    ]
)
