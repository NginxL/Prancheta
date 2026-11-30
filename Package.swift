// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Prancheta",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Prancheta",
            path: "Sources/Prancheta"
        ),
        .testTarget(
            name: "PranchetaTests",
            dependencies: ["Prancheta"],
            path: "Tests/PranchetaTests"
        ),
    ]
)
