// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Dotclick",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure logic: input parsing, screen math, failsafe, AppleScript building. AppKit only for WindowPolicy's window flags.
        .target(name: "DotclickCore"),
        // The app itself. build.sh wraps the binary in a .app bundle.
        .executableTarget(name: "Dotclick", dependencies: ["DotclickCore"]),
        .testTarget(name: "DotclickCoreTests", dependencies: ["DotclickCore"]),
    ]
)
