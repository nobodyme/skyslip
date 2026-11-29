// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Daily",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that isn't UI: the feed, when to pop, preferences, colours. Unit tested.
        .target(name: "DailyCore"),
        // The menu-bar-less app: the notch panel and its SwiftUI views.
        .executableTarget(name: "Daily", dependencies: ["DailyCore"]),
        .testTarget(
            name: "DailyCoreTests",
            dependencies: ["DailyCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
