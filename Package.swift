// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoNote",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
    ],
    targets: [
        .target(name: "TodoCore"),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
    ]
)
