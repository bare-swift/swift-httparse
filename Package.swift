// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import PackageDescription

let package = Package(
    name: "swift-httparse",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HTTPParse", targets: ["HTTPParse"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin.git", from: "1.4.0")
    ],
    targets: [
        .target(name: "HTTPParse"),
        .testTarget(
            name: "HTTPParseTests",
            dependencies: ["HTTPParse"]
        )
    ]
)
