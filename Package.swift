// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "QuickTunnel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DroppySystemCore",
            targets: ["DroppySystemCore"]
        ),
        .library(
            name: "QuickTunnel",
            type: .dynamic,
            targets: ["QuickTunnel"]
        )
    ],
    dependencies: [
        .package(path: "sdk")
    ],
    targets: [
        .target(
            name: "DroppySystemCore",
            dependencies: [
                .product(name: "DroppyKit", package: "sdk")
            ],
            path: "Core/DroppySystemCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "QuickTunnel",
            dependencies: [
                "DroppySystemCore",
                .product(name: "DroppyKit", package: "sdk")
            ],
            path: "Droplets/QuickTunnel",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
