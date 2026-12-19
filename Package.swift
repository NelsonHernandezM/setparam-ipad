// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OtoCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "OtoCore", targets: ["OtoCore"]),
    ],
    targets: [
        .target(name: "OtoCore", path: "Sources/OtoCore"),
        .testTarget(name: "OtoCoreTests", dependencies: ["OtoCore"], path: "Tests/OtoCoreTests"),
    ]
)
