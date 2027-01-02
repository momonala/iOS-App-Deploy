// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "iOSAppDeploy",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
    ],
    targets: [
        .target(name: "RedeployCore"),
        .executableTarget(name: "ios-deploy", dependencies: [
            "RedeployCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .executableTarget(name: "Redeploy", dependencies: ["RedeployCore"]),
        .testTarget(name: "RedeployCoreTests", dependencies: ["RedeployCore", "ios-deploy"]),
    ]
)
