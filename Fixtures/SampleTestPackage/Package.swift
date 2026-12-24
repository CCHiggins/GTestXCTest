// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "SampleTestPackage",
    platforms: [
        .macOS(.v12),
    ],
    dependencies: [
        .package(name: "GTestXCTest", path: "../.."),
    ],
    targets: [
        .testTarget(
            name: "SampleSwiftTests",
            dependencies: [
                .product(name: "GTestXCTest", package: "GTestXCTest"),
            ]
        ),
        .testTarget(
            name: "SampleObjCTests",
            dependencies: [
                .product(name: "GTestXCTest", package: "GTestXCTest"),
            ]
        ),
    ]
)
