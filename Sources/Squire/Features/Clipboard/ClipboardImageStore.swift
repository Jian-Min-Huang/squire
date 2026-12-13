import AppKit
import ClipboardCore
import CryptoKit
import ImageIO
import SquireKit
import UniformTypeIdentifiers

/// Copied images as PNG files named by their SHA-256, next to the history, with cached thumbnails.
@MainActor
final class ClipboardImageStore {
    let directory: String
    private let thumbnails = NSCache<NSString, NSImage>()
    private let previews = NSCache<NSString, NSImage>()

    init(directory: String) {
        self.directory = directory
        previews.countLimit = 8
    }

    func url(for file: String) -> URL {
        URL(fileURLWithPath: directory).appendingPathComponent(file)
    }

    /// Converts and hashes off the main thread: a screenshot's TIFF can take a moment.
    nonisolated static func prepare(_ data: Data, isPNG: Bool) async -> (png: Data, image: ClipboardImage)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let png: Data
        if isPNG {
            png = data
        } else {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            png = output as Data
        }
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let image = ClipboardImage(file: "\(hash).png", width: cgImage.width, height: cgImage.height, byteCount: png.count)
        return (png, image)
    }

    /// Writes the PNG unless a file with the same content is already there.
    func save(_ png: Data, as file: String) throws {
        try Paths.ensureDirectory(directory, isPrivate: true)
        let url = url(for: file)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try png.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func data(for file: String) -> Data? {
        FileManager.default.contents(atPath: url(for: file).path)
    }

    func delete(_ files: some Sequence<String>) {
        for file in files {
            try? FileManager.default.removeItem(at: url(for: file))
            thumbnails.removeObject(forKey: file as NSString)
            previews.removeObject(forKey: file as NSString)
        }
    }

    /// Deletes image files no history item refers to (left over from a crash or a hand edit).
    func deleteUnused(keeping used: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        delete(files.filter { $0.hasSuffix(".png") && !used.contains($0) })
    }

    /// For list rows.
    func thumbnail(for file: String) -> NSImage? {
        image(for: file, maxPixels: 64, cache: thumbnails)
    }

    /// For the detail pane.
    func preview(for file: String) -> NSImage? {
        image(for: file, maxPixels: 1400, cache: previews)
    }

    /// Decodes only as many pixels as needed, so a 5K screenshot doesn't stall the list.
    private func image(for file: String, maxPixels: Int, cache: NSCache<NSString, NSImage>) -> NSImage? {
        if let cached = cache.object(forKey: file as NSString) { return cached }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithURL(url(for: file) as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let image = NSImage(cgImage: cgImage, size: .zero)
        cache.setObject(image, forKey: file as NSString)
        return image
    }
}
