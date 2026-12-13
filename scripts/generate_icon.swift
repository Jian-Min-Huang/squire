#!/usr/bin/env swift
// Renders an emoji into Resources/AppIcon.icns. Run from the repo root: `make icon`.
import AppKit
import Foundation

func renderEmoji(_ emoji: String, size: Int) -> Data? {
    guard let ctx = CGContext(
        data: nil,
        width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    let fontSize = CGFloat(size) * 0.85
    let font = CTFontCreateWithName("AppleColorEmoji" as CFString, fontSize, nil)
    let str = NSAttributedString(string: emoji, attributes: [.font: font as Any])
    let strSize = str.size()
    let x = (CGFloat(size) - strSize.width) / 2
    let y = (CGFloat(size) - strSize.height) / 2
    str.draw(at: NSPoint(x: x, y: y))

    NSGraphicsContext.restoreGraphicsState()

    guard let cgImage = ctx.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
}

let emoji = "🛡️"
// Kept under .build (git-ignored, removed by `make clean`) so the script never deletes anything.
let iconsetDir = ".build/AppIcon.iconset"

do {
    try FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)
} catch {
    print("Failed to create \(iconsetDir): \(error.localizedDescription)")
    exit(1)
}

let sizes: [(name: String, size: Int)] = [
    ("icon_16x16",      16),
    ("icon_16x16@2x",   32),
    ("icon_32x32",      32),
    ("icon_32x32@2x",   64),
    ("icon_128x128",    128),
    ("icon_128x128@2x", 256),
    ("icon_256x256",    256),
    ("icon_256x256@2x", 512),
    ("icon_512x512",    512),
    ("icon_512x512@2x", 1024),
]

for (name, size) in sizes {
    let path = "\(iconsetDir)/\(name).png"
    guard let data = renderEmoji(emoji, size: size) else {
        print("Failed to render \(name)")
        exit(1)
    }
    do {
        try data.write(to: URL(fileURLWithPath: path))
    } catch {
        print("Failed to write \(path): \(error.localizedDescription)")
        exit(1)
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir, "-o", "Resources/AppIcon.icns"]
do {
    try iconutil.run()
} catch {
    print("Failed to run iconutil: \(error.localizedDescription)")
    exit(1)
}
iconutil.waitUntilExit()

guard iconutil.terminationStatus == 0 else {
    print("iconutil failed with status \(iconutil.terminationStatus)")
    exit(1)
}
print("Created Resources/AppIcon.icns")
