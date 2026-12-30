// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MulfetTV",
    platforms: [.iOS(.v15)],
    products: [
        .executable(name: "MulfetTV", targets: ["MulfetTV"]),
    ],
    targets: [
        .executableTarget(
            name: "MulfetTV",
            path: "Sources/MulfetTV",
            resources: [.process("Resources")]
        ),
    ]
)
