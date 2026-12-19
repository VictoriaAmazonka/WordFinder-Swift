// swift-tools-version: 6.0
import PackageDescription

// App Store screenshots: `swift run --package-path Marketing/Tools screenshots [all|capture|render] [--app path]`
let package = Package(
    name: "screenshots",
    platforms: [.macOS(.v15)],
    targets: [.executableTarget(name: "screenshots")]
)
