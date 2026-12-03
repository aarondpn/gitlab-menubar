// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GitLabKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "GitLabCore", targets: ["GitLabCore"]),
        .library(name: "GitLabServices", targets: ["GitLabServices"]),
    ],
    targets: [
        .target(name: "GitLabCore"),
        .target(name: "GitLabServices", dependencies: ["GitLabCore"]),
        .testTarget(name: "GitLabCoreTests", dependencies: ["GitLabCore"]),
        .testTarget(name: "GitLabServicesTests", dependencies: ["GitLabServices", "GitLabCore"]),
    ],
    swiftLanguageModes: [.v6]
)
