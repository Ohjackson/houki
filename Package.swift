// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Houki",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HoukiCore", targets: ["HoukiCore"]),
        .executable(name: "houki", targets: ["houki"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        .target(name: "HoukiCore"),
        .executableTarget(
            name: "houki",
            dependencies: [
                "HoukiCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(
            name: "HoukiCoreTests",
            dependencies: ["HoukiCore"]
        ),
    ]
)
