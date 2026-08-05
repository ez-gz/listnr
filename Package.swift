// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MicCheck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MicCheck", targets: ["MicCheck"])
    ],
    targets: [
        .executableTarget(
            name: "MicCheck",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "MicCheckTests",
            dependencies: ["MicCheck"]
        )
    ],
    swiftLanguageModes: [.v5]
)
