// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Skyslip",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that isn't UI: the feed, when to pop, preferences, colours. Unit tested.
        .target(name: "SkyslipCore"),
        // The menu-bar-less app: the notch panel and its SwiftUI views.
        .executableTarget(name: "Skyslip", dependencies: ["SkyslipCore"]),
        .testTarget(
            name: "SkyslipCoreTests",
            dependencies: ["SkyslipCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
