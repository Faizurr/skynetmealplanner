// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RedditCore",
    platforms: [.watchOS(.v11), .iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "RedditCore", targets: ["RedditCore"])
    ],
    targets: [
        .target(name: "RedditCore"),
        .testTarget(
            name: "RedditCoreTests",
            dependencies: ["RedditCore"],
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v6]
)
