// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoNote",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
        .executable(name: "todo-note", targets: ["todo-note"]),
    ],
    targets: [
        .target(name: "TodoCore"),
        .executableTarget(name: "todo-note", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
        .testTarget(name: "HelperTests", dependencies: ["todo-note", "TodoCore"]),
    ]
)
