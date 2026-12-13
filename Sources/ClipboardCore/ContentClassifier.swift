import Foundation

/// Recognizes links and colors in copied text, and describes text for list rows and details.
public enum ContentClassifier {
    public static func kind(of content: ClipboardContent) -> ClipboardKind {
        switch content {
        case .image: return .image
        case .files: return .file
        case .text(let text):
            if isLink(text) { return .link }
            if hexColor(text) != nil { return .color }
            return .text
        }
    }

    /// A single web, mail or file URL with nothing else around it.
    public static func isLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 4096, !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased()
        else { return false }
        switch scheme {
        case "http", "https", "ftp":
            return !(url.host ?? "").isEmpty
        case "mailto", "file":
            return trimmed.count > scheme.count + 1
        default:
            return false
        }
    }

    public struct RGBA: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public let alpha: Double
    }

    /// `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA`, components 0…1.
    public static func hexColor(_ text: String) -> RGBA? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        var digits = String(trimmed.dropFirst())
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count <= 4 {
            digits = digits.map { "\($0)\($0)" }.joined()
        }
        if digits.count == 6 {
            digits += "ff"
        }
        guard let value = UInt32(digits, radix: 16) else { return nil }
        func component(_ shift: UInt32) -> Double { Double((value >> shift) & 0xFF) / 255 }
        return RGBA(red: component(24), green: component(16), blue: component(8), alpha: component(0))
    }

    /// The first line with something on it, whitespace runs collapsed, at most `limit` characters:
    /// what a list row shows for a text item.
    public static func title(of text: String, limit: Int = 300) -> String {
        let head = text.prefix(limit * 8)
        let line = head.split(whereSeparator: \.isNewline)
            .first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.count > limit ? String(collapsed.prefix(limit - 1)) + "…" : collapsed
    }

    public struct TextStats: Equatable, Sendable {
        public let characters: Int
        public let words: Int
        public let lines: Int
    }

    /// Characters as people count them, words by the system's word breaks (which also splits
    /// Chinese), and lines.
    public static func stats(of text: String) -> TextStats {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            words += 1
        }
        let lines = text.isEmpty ? 0 : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
        return TextStats(characters: text.count, words: words, lines: lines)
    }
}
