#!/usr/bin/env swift
// Renders Resources/AppIcon-source.png (square, full-bleed artwork, 1024 px or more) into
// Resources/AppIcon.icns, masked to the macOS 26 app icon shape, and the same icon at 256 px into
// docs/icon.png for the README (shown at 128 pt). Run from the repo root: `make icon`.
//
// The shape was measured from macOS 26.5's own icons (NSWorkspace.icon(forFile:) drawn at 1024 px):
// an 824 px body, 100 px in from every edge, with smoothed corners of radius 214 and smoothing 0.65.
// That differs from Notes.app in 470 pixels, all on the anti-aliased edge. An icns whose shape doesn't
// match is shown shrunk inside a grey rounded square. No shadow is drawn: the system adds the same
// drop shadow it gives its own icons.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let sourcePath = "Resources/AppIcon-source.png"
let outputPath = "Resources/AppIcon.icns"
let readmeIconPath = "docs/icon.png"
let readmeIconSize = 256
// Kept under .build (git-ignored, removed by `make clean`) so the script never deletes anything.
let iconsetDir = ".build/AppIcon.iconset"

let canvas: CGFloat = 1024
let bodyInset: CGFloat = 100
let cornerRadius: CGFloat = 214
let cornerSmoothing: CGFloat = 0.65

func fail(_ message: String) -> Never {
    print(message)
    exit(1)
}

/// A rounded rect whose corners use Figma's corner smoothing (0 gives circular corners), the
/// construction from Figma's "Desperately seeking squircles": each corner is a cubic leaving the
/// straight edge, a circular arc of `radius` around the diagonal, and the mirrored cubic.
func smoothRoundedRect(_ rect: CGRect, radius r: CGFloat, smoothing s: CGFloat) -> CGPath {
    let p = min((1 + s) * r, min(rect.width, rect.height) / 2) // edge length each corner takes
    let arcAngle = (1 - s) * .pi / 2
    let arcSide = sin(arcAngle / 2) * r * sqrt(2)              // the arc's extent along each axis
    let alpha = (.pi / 2 - arcAngle) / 2
    let beta = s * .pi / 4
    let c = r * tan(alpha / 2) * cos(beta)
    let d = c * tan(beta)
    let b = (p - arcSide - c - d) / 3
    let a = 2 * b
    let arcHandle = 4 / 3 * tan(arcAngle / 4)                  // cubic approximation of the arc

    // Corners in drawing order; each is reached travelling along u and left travelling along v.
    let corners: [(corner: CGPoint, u: CGVector, v: CGVector)] = [
        (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)),
        (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0)),
        (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)),
        (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0)),
    ]
    let path = CGMutablePath()
    for (index, (k, u, v)) in corners.enumerated() {
        // A point given in the corner's frame: du along u (negative before the corner), dv along v.
        func point(_ du: CGFloat, _ dv: CGFloat) -> CGPoint {
            CGPoint(x: k.x + du * u.dx + dv * v.dx, y: k.y + du * u.dy + dv * v.dy)
        }
        let start = point(-p, 0)
        if index == 0 { path.move(to: start) } else { path.addLine(to: start) }

        let arcStart = (du: -p + a + b + c, dv: d)
        let arcEnd = (du: arcStart.du + arcSide, dv: arcStart.dv + arcSide)
        path.addCurve(to: point(arcStart.du, arcStart.dv),
                      control1: point(-p + a, 0), control2: point(-p + a + b, 0))
        // The arc's circle is centred at (-r, r); its tangent is the radius turned a quarter turn.
        let startTangent = (du: -(arcStart.dv - r), dv: arcStart.du + r)
        let endTangent = (du: -(arcEnd.dv - r), dv: arcEnd.du + r)
        path.addCurve(to: point(arcEnd.du, arcEnd.dv),
                      control1: point(arcStart.du + arcHandle * startTangent.du, arcStart.dv + arcHandle * startTangent.dv),
                      control2: point(arcEnd.du - arcHandle * endTangent.du, arcEnd.dv - arcHandle * endTangent.dv))
        path.addCurve(to: point(0, p),
                      control1: point(arcEnd.du + d, arcEnd.dv + c), control2: point(arcEnd.du + d, arcEnd.dv + b + c))
    }
    path.closeSubpath()
    return path
}

func render(_ artwork: CGImage, size: Int) -> CGImage? {
    guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: size, height: size,
              bitsPerComponent: 8, bytesPerRow: 0,
              space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }
    let scale = CGFloat(size) / canvas
    let body = CGRect(x: 0, y: 0, width: canvas, height: canvas)
        .insetBy(dx: bodyInset, dy: bodyInset)
        .applying(CGAffineTransform(scaleX: scale, y: scale))
    ctx.interpolationQuality = .high
    ctx.addPath(smoothRoundedRect(body, radius: cornerRadius * scale, smoothing: cornerSmoothing))
    ctx.clip()
    ctx.draw(artwork, in: body)
    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to path: String) -> Bool {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let destination = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else {
        return false
    }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: sourcePath) as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fail("Failed to read \(sourcePath)")
}
guard artwork.width == artwork.height, artwork.width >= Int(canvas) else {
    fail("\(sourcePath) is \(artwork.width)×\(artwork.height); it must be square and at least \(Int(canvas)) px")
}

do {
    try FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)
} catch {
    fail("Failed to create \(iconsetDir): \(error.localizedDescription)")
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
    guard let image = render(artwork, size: size) else { fail("Failed to render \(name)") }
    guard writePNG(image, to: path) else { fail("Failed to write \(path)") }
}

guard let readmeIcon = render(artwork, size: readmeIconSize) else { fail("Failed to render \(readmeIconPath)") }
guard writePNG(readmeIcon, to: readmeIconPath) else { fail("Failed to write \(readmeIconPath)") }

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir, "-o", outputPath]
do {
    try iconutil.run()
} catch {
    fail("Failed to run iconutil: \(error.localizedDescription)")
}
iconutil.waitUntilExit()

guard iconutil.terminationStatus == 0 else {
    fail("iconutil failed with status \(iconutil.terminationStatus)")
}
print("Created \(outputPath) and \(readmeIconPath)")
