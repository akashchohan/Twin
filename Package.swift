// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Twin",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TwinCore", targets: ["TwinCore"]),
        .executable(name: "TwinWebHost", targets: ["TwinWebHost"]),
        .executable(name: "Twin", targets: ["TwinApp"])
    ],
    targets: [
        .target(
            name: "TwinCore",
            path: "Sources/TwinCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("WebKit")
            ]
        ),
        .executableTarget(
            name: "TwinWebHost",
            path: "Sources/TwinWebHost",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "TwinApp",
            dependencies: ["TwinCore"],
            path: "Sources/TwinApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "TwinCoreTests",
            dependencies: ["TwinCore"],
            path: "Tests/TwinCoreTests"
        )
    ]
)
