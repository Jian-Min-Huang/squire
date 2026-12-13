// swift-tools-version: 6.2
import PackageDescription

// One Foundation-only core per feature, on top of SquireKit's shared pieces, so a feature's logic
// can't reach into another's. The AppKit executable wires them together. A new feature (Emoji,
// Voice) adds its own `<Name>Core` target and a folder under Sources/Squire/Features.
let package = Package(
    name: "Squire",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "SquireKit",
            path: "Sources/SquireKit"
        ),
        .target(
            name: "ClipboardCore",
            dependencies: ["SquireKit"],
            path: "Sources/ClipboardCore"
        ),
        .target(
            name: "SnippetCore",
            dependencies: ["SquireKit"],
            path: "Sources/SnippetCore"
        ),
        .executableTarget(
            name: "Squire",
            dependencies: ["SquireKit", "ClipboardCore", "SnippetCore"],
            path: "Sources/Squire"
        ),
    ]
)
