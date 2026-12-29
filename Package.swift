// swift-tools-version:5.9
// SPDX-License-Identifier: MIT

import PackageDescription

let package = Package(
    name: "Babble",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "BabbleCore",
            path: "Sources/BabbleCore"
        ),
        .executableTarget(
            name: "Babble",
            dependencies: ["BabbleCore"],
            path: "Sources/Babble"
        ),
        .testTarget(
            name: "BabbleTests",
            dependencies: ["BabbleCore"],
            path: "Tests/BabbleTests"
        )
    ]
)
