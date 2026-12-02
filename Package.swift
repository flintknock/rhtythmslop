// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "FretPulseMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "FretPulse", targets: ["FretPulse"])
    ],
    targets: [
        .executableTarget(
            name: "FretPulse",
            path: "FretPulse.swiftpm",
            exclude: ["Package.swift"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("GameController"),
                .linkedFramework("QuartzCore")
            ]
        )
    ]
)
