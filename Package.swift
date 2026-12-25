// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StickyNotesMCP",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
        .executable(name: "sticky-notes", targets: ["sticky-notes"]),
        .executable(name: "StickyNotesMCP", targets: ["StickyNotesMCP"]),
    ],
    targets: [
        .target(name: "TodoCore"),
        .executableTarget(name: "sticky-notes", dependencies: ["TodoCore"]),
        .executableTarget(name: "StickyNotesMCP", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
        .testTarget(name: "HelperTests", dependencies: ["sticky-notes", "TodoCore"]),
        .testTarget(name: "AppTests", dependencies: ["StickyNotesMCP", "TodoCore"]),
    ]
)
