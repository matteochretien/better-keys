// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BetterKeys",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BetterKeys", targets: ["BetterKeys"])
    ],
    targets: [
        // The space-switching engine, copied from InstantSpaceSwitcher (MIT).
        // See Sources/SpaceKit/README-VENDORED.md.
        .target(
            name: "SpaceKit",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "BetterKeys",
            dependencies: ["SpaceKit"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
