// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PhotoFrame",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PhotoFrame", path: "Sources/PhotoFrame")
    ]
)
