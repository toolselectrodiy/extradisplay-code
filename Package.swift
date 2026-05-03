// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "ExtraDisplay",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "ExtraDisplay", targets: ["ExtraDisplay"]),
    ],
    dependencies: [
        .package(url: "https://github.com/livekit/webrtc-xcframework", exact: "144.7559.04"),
    ],
    targets: [
        .executableTarget(
            name: "ExtraDisplay",
            dependencies: [
                .product(name: "LiveKitWebRTC", package: "webrtc-xcframework"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
