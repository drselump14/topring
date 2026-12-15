// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RingView",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/stasel/WebRTC.git", "130.0.0"..<"999.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "RingView",
            dependencies: [.product(name: "WebRTC", package: "WebRTC")],
            linkerSettings: [
                // WebRTC is a dynamic framework: find it next to the binary
                // (swift run) or in the app bundle's Frameworks folder.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
