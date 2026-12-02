// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DisplayPlus",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DisplayPlus", targets: ["DisplayPlus"])
    ],
    targets: [
        .target(
            name: "CDisplayShim",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "DisplayPlus",
            dependencies: ["CDisplayShim"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
