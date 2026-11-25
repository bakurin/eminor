// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "EMinor",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "EMinorCore", targets: ["EMinorCore"])
    ],
    targets: [
        .target(
            name: "EMinorCore",
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "EMinorTestSupport",
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "EMinorCoreTests",
            dependencies: ["EMinorCore", "EMinorTestSupport"],
            swiftSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
    ]
)
