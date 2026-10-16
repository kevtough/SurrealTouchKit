// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SurrealTouchKit",
    platforms: [
        .visionOS(.v2),
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "SurrealTouchKit", targets: ["SurrealTouchKit"]),
        .executable(name: "surreal-sniff", targets: ["surreal-sniff"])
    ],
    targets: [
        .target(name: "SurrealTouchKit"),
        .executableTarget(name: "surreal-sniff")
    ]
)
