import Foundation

/// The app that had focus when something was copied.
public struct SourceApp: Codable, Equatable, Sendable {
    public var bundleID: String?
    public var name: String?

    enum CodingKeys: String, CodingKey {
        case bundleID = "bundle-id"
        case name
    }

    public init(bundleID: String?, name: String?) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// A copied image, stored as a PNG next to the history file.
public struct ClipboardImage: Codable, Equatable, Sendable {
    /// File name in the images directory: the PNG's SHA-256, so equal images share one file.
    public var file: String
    public var width: Int
    public var height: Int
    public var byteCount: Int

    enum CodingKeys: String, CodingKey {
        case file, width, height
        case byteCount = "byte-count"
    }

    public init(file: String, width: Int, height: Int, byteCount: Int) {
        self.file = file
        self.width = width
        self.height = height
        self.byteCount = byteCount
    }
}

/// What was on the clipboard, reduced to what Squire keeps: plain text, one image, or file paths.
public enum ClipboardContent: Equatable, Sendable {
    case text(String)
    case image(ClipboardImage)
    case files([String])

    /// Equal for the same text, image or files, whatever else was copied with them.
    func isSameContent(as other: ClipboardContent) -> Bool {
        switch (self, other) {
        case let (.text(a), .text(b)):   return a == b
        case let (.image(a), .image(b)): return a.file == b.file
        case let (.files(a), .files(b)): return a == b
        default:                         return false
        }
    }

    /// The text, for text content.
    public var text: String? {
        if case .text(let text) = self { return text }
        return nil
    }
}

/// How an item is shown and filtered. Links and colors are text that looks like one.
public enum ClipboardKind: String, CaseIterable, Sendable {
    case text
    case link
    case color
    case image
    case file

    public var displayName: String {
        switch self {
        case .text:  return "Text"
        case .link:  return "Link"
        case .color: return "Color"
        case .image: return "Image"
        case .file:  return "File"
        }
    }
}

public struct ClipboardItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let content: ClipboardContent
    /// Derived from `content` when created or loaded, so changes to the rules apply to old items.
    public let kind: ClipboardKind
    public var pinned: Bool
    public var firstCopied: TimeInterval
    public var lastCopied: TimeInterval
    public var copyCount: Int
    /// Nil for what Squire itself copied.
    public var sourceApp: SourceApp?

    public init(
        id: String = UUID().uuidString,
        content: ClipboardContent,
        pinned: Bool = false,
        firstCopied: TimeInterval,
        lastCopied: TimeInterval,
        copyCount: Int = 1,
        sourceApp: SourceApp?
    ) {
        self.id = id
        self.content = content
        self.kind = ContentClassifier.kind(of: content)
        self.pinned = pinned
        self.firstCopied = firstCopied
        self.lastCopied = lastCopied
        self.copyCount = copyCount
        self.sourceApp = sourceApp
    }

    enum CodingKeys: String, CodingKey {
        case id, type, text, image, files, pinned
        case firstCopied = "first-copied"
        case lastCopied = "last-copied"
        case copyCount = "copy-count"
        case sourceApp = "source-app"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let content: ClipboardContent
        switch try container.decode(String.self, forKey: .type) {
        case "text":  content = .text(try container.decode(String.self, forKey: .text))
        case "image": content = .image(try container.decode(ClipboardImage.self, forKey: .image))
        case "files": content = .files(try container.decode([String].self, forKey: .files))
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container,
                debugDescription: "\"\(other)\" is not one of \"text\", \"image\", \"files\""
            )
        }
        self.init(
            id: try container.decode(String.self, forKey: .id),
            content: content,
            pinned: try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false,
            firstCopied: try container.decode(TimeInterval.self, forKey: .firstCopied),
            lastCopied: try container.decode(TimeInterval.self, forKey: .lastCopied),
            copyCount: try container.decodeIfPresent(Int.self, forKey: .copyCount) ?? 1,
            sourceApp: try container.decodeIfPresent(SourceApp.self, forKey: .sourceApp)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        switch content {
        case .text(let text):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case .image(let image):
            try container.encode("image", forKey: .type)
            try container.encode(image, forKey: .image)
        case .files(let files):
            try container.encode("files", forKey: .type)
            try container.encode(files, forKey: .files)
        }
        if pinned {
            try container.encode(true, forKey: .pinned)
        }
        try container.encode(firstCopied, forKey: .firstCopied)
        try container.encode(lastCopied, forKey: .lastCopied)
        try container.encode(copyCount, forKey: .copyCount)
        try container.encodeIfPresent(sourceApp, forKey: .sourceApp)
    }
}
