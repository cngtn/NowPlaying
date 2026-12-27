// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NowPlaying",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .executable(name: "NowPlaying", targets: ["NowPlaying"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Aeastr/Portal.git", branch: "main"),
    ],
    targets: [
        .executableTarget(
            name: "NowPlaying",
            dependencies: [
                .product(name: "Portal", package: "Portal"),
            ],
            path: "Sources/NowPlaying",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
    ]
)
