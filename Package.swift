// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "EMinor",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "EMinorCore", targets: ["EMinorCore"]),
        .library(name: "EMinorCoreApple", targets: ["EMinorCoreApple"]),
        .library(name: "EMinorAppCore", targets: ["EMinorAppCore"]),
        .library(name: "EMinorCLIKit", targets: ["EMinorCLIKit"]),
        .executable(name: "eminor", targets: ["eminor"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        .package(url: "https://github.com/swiftlang/swift-markdown", from: "0.6.0"),
    ],
    targets: [
        .target(
            name: "EMinorCore",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown")
            ],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "EMinorCoreApple",
            dependencies: ["EMinorCore"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "EMinorAppCore",
            dependencies: ["EMinorCore", "EMinorCoreApple"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "EMinorCLIKit",
            dependencies: [
                "EMinorCore",
                .target(name: "EMinorCoreApple", condition: .when(platforms: [.macOS, .iOS])),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .executableTarget(
            name: "eminor",
            dependencies: ["EMinorCLIKit"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "EMinorTestSupport",
            dependencies: ["EMinorCore"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "EMinorCoreTests",
            dependencies: [
                "EMinorCore",
                "EMinorTestSupport",
                .product(name: "Markdown", package: "swift-markdown"),
            ],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "EMinorCoreAppleTests",
            dependencies: ["EMinorCoreApple", "EMinorCore", "EMinorTestSupport"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "EMinorAppCoreTests",
            dependencies: ["EMinorAppCore", "EMinorCore", "EMinorCoreApple", "EMinorTestSupport"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "EMinorCLIKitTests",
            dependencies: [
                "EMinorCLIKit",
                "EMinorCore",
                .target(name: "EMinorCoreApple", condition: .when(platforms: [.macOS, .iOS])),
                "EMinorTestSupport",
            ],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
    ]
)
