// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SurrealTouchKit",
    platforms: [
        .visionOS(.v1),
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "SurrealTouchKit", targets: ["SurrealTouchKit"]),
        .executable(name: "surreal-sniff", targets: ["surreal-sniff"]),
        .executable(name: "SurrealPointer", targets: ["SurrealPointer"])
    ],
    targets: [
        .target(name: "SurrealTouchKit"),
        .executableTarget(name: "surreal-sniff"),
        // macOS menu-bar app: point to move the cursor, trigger to click, stick for WASD.
        .executableTarget(name: "SurrealPointer", dependencies: ["SurrealTouchKit"])
    ]
)
