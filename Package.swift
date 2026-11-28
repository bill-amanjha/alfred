// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Alfred",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Alfred", targets: ["Alfred"]),
    ],
    targets: [
        // Model, day logic, storage and geometry. No UI, so it is easy to test.
        .target(name: "AlfredCore"),
        // The app: floating bubble, overlay, menu bar, history window.
        .executableTarget(name: "Alfred", dependencies: ["AlfredCore"]),
        .testTarget(name: "AlfredCoreTests", dependencies: ["AlfredCore"]),
    ]
)
