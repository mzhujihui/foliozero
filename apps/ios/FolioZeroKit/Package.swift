// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FolioZeroKit",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "FolioZeroKit",
            targets: ["FolioZeroKit"]
        ),
    ],
    targets: [
        .target(
            name: "FolioZeroKit",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "FolioZeroKitTests",
            dependencies: ["FolioZeroKit"]
        ),
    ]
)
