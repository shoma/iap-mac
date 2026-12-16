// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "IAPMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "IAPMac", targets: ["IAPMac"]),
        .library(name: "IAPMacCore", targets: ["IAPMacCore"])
    ],
    targets: [
        .target(
            name: "IAPMacCore",
            path: "Sources/IAPMacCore"
        ),
        .executableTarget(
            name: "IAPMac",
            dependencies: ["IAPMacCore"],
            path: "Sources/IAPMac"
        ),
        .executableTarget(
            name: "IAPMacTestsRunner",
            dependencies: ["IAPMacCore"],
            path: "Sources/IAPMacTestsRunner"
        ),
        .testTarget(
            name: "IAPMacCoreTests",
            dependencies: ["IAPMacCore"],
            path: "Tests/IAPMacCoreTests"
        )
    ]
)
