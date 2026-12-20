// swift-tools-version:5.9
// SPDX-License-Identifier: MIT

import PackageDescription

let package = Package(
    name: "Babble",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CTranscribe"),
        .executableTarget(
            name: "Babble",
            dependencies: ["CTranscribe"],
            path: "Sources/Babble"
        )
    ]
)
