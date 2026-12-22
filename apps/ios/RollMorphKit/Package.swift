// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RollMorphKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "RollMorphKit",
            targets: ["RollMorphKit"]
        )
    ],
    targets: [
        .target(
            name: "RollMorphKit",
            path: "Sources/RollMorphKit"
        ),
        .testTarget(
            name: "RollMorphKitTests",
            dependencies: ["RollMorphKit"],
            path: "Tests/RollMorphKitTests"
        )
    ]
)
