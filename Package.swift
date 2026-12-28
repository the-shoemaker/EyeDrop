// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EyeDrop",
    platforms: [.macOS(.v14)],
    dependencies: [
        // In-app updates (GitHub releases plus a signed appcast).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.4"),
    ],
    targets: [
        .executableTarget(
            name: "EyeDrop",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/EyeDrop",
            linkerSettings: [
                // Sparkle.framework ships inside EyeDrop.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        )
    ]
)
