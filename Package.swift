// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MM3AControl",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "MM3AControl",
            targets: ["MM3AControl"]
        )
    ],
    targets: [
        .executableTarget(
            name: "MM3AControl",
            path: "Sources/MM3AControl",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
