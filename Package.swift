// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "iOSAppDeploy",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
    ],
    targets: [
        .target(name: "DeployKit"),
        .executableTarget(name: "ios-deploy", dependencies: [
            "DeployKit", .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .executableTarget(name: "MenuBarApp", dependencies: ["DeployKit"]),
        .testTarget(name: "DeployKitTests", dependencies: ["DeployKit", "ios-deploy"]),
    ]
)
