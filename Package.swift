// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
    .swiftLanguageMode(.v6)
]

let package = Package(
    name: "OnboardStudio",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ProjectModel", targets: ["ProjectModel"]),
        .library(name: "TelemetryKit", targets: ["TelemetryKit"]),
        .library(name: "Importers", targets: ["Importers"]),
        .library(name: "GPMFKit", targets: ["GPMFKit"]),
        .library(name: "RenderKit", targets: ["RenderKit"]),
        .library(name: "MediaKit", targets: ["MediaKit"]),
        .library(name: "Scripting", targets: ["Scripting"]),
        .library(name: "YouTubeKit", targets: ["YouTubeKit"]),
        .executable(name: "onboard", targets: ["OnboardStudioCLI"]),
        .executable(name: "OnboardStudioApp", targets: ["OnboardStudioApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2")
    ],
    targets: [
        // MARK: Libraries
        .target(
            name: "ProjectModel", dependencies: ["TelemetryKit"], resources: [.copy("Resources/Tracks")],
            swiftSettings: strict),
        .target(name: "TelemetryKit", resources: [.copy("Resources/circuits.csv")], swiftSettings: strict),
        .target(name: "GPMFKit", dependencies: ["TelemetryKit"], swiftSettings: strict),
        .target(name: "Importers", dependencies: ["TelemetryKit", "GPMFKit"], swiftSettings: strict),
        .target(name: "RenderKit", dependencies: ["ProjectModel", "TelemetryKit"], swiftSettings: strict),
        .target(
            name: "MediaKit",
            dependencies: ["ProjectModel", "TelemetryKit", "RenderKit", "Importers", "GPMFKit", "Scripting"],
            // The traffic detector (#573): YOLOX-Nano, Megvii's Apache-2.0 weights, compiled for Core
            // ML by Scripts/make-traffic-detector.py; its licence ships beside it.
            resources: [.copy("Resources/TrafficDetector.mlmodelc"), .copy("Resources/YOLOX-LICENSE.txt")],
            swiftSettings: strict
        ),
        .target(name: "Scripting", dependencies: ["RenderKit", "TelemetryKit", "ProjectModel"], swiftSettings: strict),
        .target(name: "YouTubeKit", swiftSettings: strict),

        // MARK: Executables
        .executableTarget(
            name: "OnboardStudioCLI",
            dependencies: [
                "ProjectModel", "TelemetryKit", "Importers", "GPMFKit", "RenderKit", "MediaKit", "Scripting",
                "YouTubeKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: strict
        ),
        // The SwiftUI app. Also compiled by the XcodeGen project (project.yml) as OnboardStudio.app,
        // where Sparkle is added; here it builds as a plain executable for `swift run`.
        .executableTarget(
            name: "OnboardStudioApp",
            dependencies: [
                "ProjectModel", "TelemetryKit", "Importers", "GPMFKit", "RenderKit", "MediaKit", "Scripting",
                "YouTubeKit",
            ],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),

        // MARK: Tests
        .testTarget(name: "ProjectModelTests", dependencies: ["ProjectModel", "Importers"], swiftSettings: strict),
        .testTarget(name: "TelemetryKitTests", dependencies: ["TelemetryKit"], swiftSettings: strict),
        .testTarget(
            name: "ImportersTests",
            dependencies: ["Importers"],
            resources: [.copy("../Fixtures")],
            swiftSettings: strict
        ),
        .testTarget(name: "RenderKitTests", dependencies: ["RenderKit", "Importers"], swiftSettings: strict),
        .testTarget(name: "GPMFKitTests", dependencies: ["GPMFKit"], swiftSettings: strict),
        .testTarget(
            name: "MediaKitTests",
            dependencies: ["MediaKit"],
            resources: [.copy("../Fixtures")],
            swiftSettings: strict
        ),
        .testTarget(name: "ScriptingTests", dependencies: ["Scripting", "Importers"], swiftSettings: strict),
        .testTarget(name: "YouTubeKitTests", dependencies: ["YouTubeKit"], swiftSettings: strict),
        .testTarget(name: "OnboardStudioAppTests", dependencies: ["OnboardStudioApp"], swiftSettings: strict),
    ]
)
