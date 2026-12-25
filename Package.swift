// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Infer-digitum-tuum-huc",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "QuotaCore", targets: ["QuotaCore"]),
        .executable(name: "Infer", targets: ["InferApp"])
    ],
    targets: [
        .target(name: "QuotaCore"),
        .executableTarget(
            name: "InferApp",
            dependencies: ["QuotaCore"],
            resources: [
                .copy("Resources/Icons"),
                .copy("Resources/Fonts"),
                .copy("Resources/Images")
            ]
        ),
        .testTarget(name: "QuotaCoreTests", dependencies: ["QuotaCore"])
    ]
)
