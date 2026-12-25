// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "GTestXCTest",
    platforms: [
        .macOS(.v12),
        .iOS(.v15),
        .tvOS(.v15),
        .watchOS(.v8),
    ],
    products: [
        .library(
            name: "GTestXCTest",
            type: .dynamic,
            targets: ["GTestXCTest", "GTestXCTestSwift"]
        ),
    ],
    targets: [
        .target(
            name: "GTestBridge",
            exclude: [
                "third_party/googletest",
            ],
            sources: [
                "GTestBridge.cc",
            ],
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("third_party/googletest/googletest"),
                .headerSearchPath("third_party/googletest/googletest/include"),
            ]
        ),
        .target(
            name: "GTestXCTestCore",
            dependencies: [
                "GTestBridge",
            ],
            publicHeadersPath: "include"
        ),
        .target(
            name: "GTestXCTest",
            dependencies: [
                "GTestXCTestCore",
            ],
            publicHeadersPath: "include"
        ),
        .target(
            name: "GTestXCTestSwift",
            dependencies: [
                "GTestXCTest",
            ]
        ),
        .testTarget(
            name: "GTestBridgeTests",
            dependencies: [
                "GTestBridge",
            ]
        ),
        .testTarget(
            name: "GTestXCTestTests",
            dependencies: [
                "GTestXCTestCore",
            ]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
