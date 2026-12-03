// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "maczadig",
    platforms: [.macOS(.v12)],
    targets: [
        .systemLibrary(name: "CLibUSB", path: "Sources/CLibUSB"),
        .executableTarget(
            name: "maczadig",
            dependencies: ["CLibUSB"],
            linkerSettings: [
                .unsafeFlags(["-L/opt/homebrew/lib", "-L/usr/local/lib"]),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
    ]
)
