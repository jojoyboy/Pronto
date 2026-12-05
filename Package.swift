// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pronto",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ProntoCore", targets: ["ProntoCore"]),
        .executable(name: "Pronto", targets: ["ProntoApp"])
    ],
    targets: [
        .target(
            name: "ProntoCore",
            path: "Sources/ProntoCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "ProntoApp",
            dependencies: ["ProntoCore"],
            path: "Sources/ProntoApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "ProntoTests",
            dependencies: ["ProntoCore"],
            path: "Sources/ProntoTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
