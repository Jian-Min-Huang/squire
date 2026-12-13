import Foundation

/// Why a JSON file Squire reads can't be used, worded for someone fixing it by hand: it names the
/// key path (e.g. `clipboard.retention-days`) or, for malformed JSON, the line and column.
/// Adapted from PhemeMurmur.
public struct ConfigError: LocalizedError, Equatable {
    public let message: String

    public var errorDescription: String? { message }

    public init(message: String) {
        self.message = message
    }

    /// `file` names the file when the problem isn't inside a key (empty object, bad JSON).
    public init(_ error: DecodingError, file: String = "config.json") {
        func at(_ path: [CodingKey]) -> String {
            guard !path.isEmpty else { return file }
            var text = ""
            for key in path {
                if let index = key.intValue {
                    text += "[\(index)]"
                } else {
                    text += text.isEmpty ? key.stringValue : ".\(key.stringValue)"
                }
            }
            return text
        }
        switch error {
        case .dataCorrupted(let context) where context.codingPath.isEmpty:
            // Foundation reports where the syntax error is in the underlying error.
            let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            message = "Invalid JSON in \(file): \(detail ?? context.debugDescription)"
        case .dataCorrupted(let context):
            message = "\(at(context.codingPath)): \(context.debugDescription)"
        case .typeMismatch(let type, let context):
            message = "\(at(context.codingPath)): expected \(Self.jsonType(type))"
        case .valueNotFound(let type, let context):
            message = "\(at(context.codingPath)): expected \(Self.jsonType(type)), found null"
        case .keyNotFound(let key, let context):
            message = "\(at(context.codingPath)): missing \"\(key.stringValue)\""
        @unknown default:
            message = error.localizedDescription
        }
    }

    private static func jsonType(_ type: Any.Type) -> String {
        switch type {
        case is Bool.Type:     return "true or false"
        case is String.Type:   return "a string"
        case is Int.Type:      return "a whole number"
        case is Double.Type:   return "a number"
        case is [String].Type: return "an array of strings"
        default:               return "an object"
        }
    }
}

/// Matches any key, so a decoder can list every key present in a JSON object.
private struct AnyCodingKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Decoder {
    /// Throws on a key `Keys` doesn't list, so a typo like `"retention-day"` is reported instead
    /// of silently ignored.
    public func rejectUnknownKeys<Keys: CodingKey & CaseIterable>(_: Keys.Type) throws {
        let container = try container(keyedBy: AnyCodingKey.self)
        let known = Set(Keys.allCases.map(\.stringValue))
        let unknown = container.allKeys.filter { !known.contains($0.stringValue) }
        if let first = unknown.min(by: { $0.stringValue < $1.stringValue }) {
            throw DecodingError.dataCorruptedError(forKey: first, in: container, debugDescription: "unknown key")
        }
    }

    /// Decodes a string that must be one of `T`'s raw values, listing the allowed ones when it isn't.
    public func decodeCase<T: RawRepresentable & CaseIterable>(of _: T.Type) throws -> T where T.RawValue == String {
        let container = try singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = T(rawValue: raw) else {
            let allowed = T.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(raw)\" is not one of \(allowed)")
        }
        return value
    }
}

extension KeyedDecodingContainer {
    /// Decodes a whole number that must lie in `range`, naming the range when it doesn't.
    public func decodeIfPresent(_: Int.Type, forKey key: Key, in range: ClosedRange<Int>) throws -> Int? {
        guard let value = try decodeIfPresent(Int.self, forKey: key) else { return nil }
        guard range.contains(value) else {
            throw DecodingError.dataCorruptedError(
                forKey: key, in: self,
                debugDescription: "\(value) is out of range; use \(range.lowerBound)–\(range.upperBound)"
            )
        }
        return value
    }
}

/// Edits a JSON document as text, so a change made from the menu bar keeps the user's formatting,
/// key order and spacing.
public enum JSONEdit {
    /// Returns `content` with the value at `path` (object keys from the root) replaced by `value`,
    /// which must already be JSON text. Missing objects along the path are added after the `{` of
    /// the last one that exists. Returns nil when `content` isn't a JSON object, or something on the
    /// path isn't an object.
    public static func setting(_ path: [String], to value: String, in content: String) -> String? {
        guard !path.isEmpty else { return nil }
        var bytes = Array(content.utf8)
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) is [String: Any] else { return nil }
        let scanner = JSONScanner(bytes: bytes)
        var objectStart = scanner.skipWhitespace(0)
        for (depth, key) in path.enumerated() {
            guard let members = scanner.members(ofObjectAt: objectStart) else { return nil }
            guard let member = members.last(where: { $0.key == key }) else {
                let entry = nestedEntry(Array(path[depth...]), value: value, depth: depth + 1)
                let text = "\n" + indent(depth + 1) + entry + (members.isEmpty ? "\n" + indent(depth) : ",")
                bytes.insert(contentsOf: Array(text.utf8), at: objectStart + 1)
                return String(decoding: bytes, as: UTF8.self)
            }
            if depth == path.count - 1 {
                bytes.replaceSubrange(member.value, with: Array(value.utf8))
                return String(decoding: bytes, as: UTF8.self)
            }
            objectStart = member.value.lowerBound
        }
        return nil
    }

    /// A string as JSON text, quotes included.
    public static func string(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Strings as a one-line JSON array.
    public static func stringArray(_ values: [String]) -> String {
        "[" + values.map(string).joined(separator: ", ") + "]"
    }

    /// `"a": {"b": value}` over several lines, for keys missing from the document.
    private static func nestedEntry(_ path: [String], value: String, depth: Int) -> String {
        guard path.count > 1 else { return "\(string(path[0])): \(value)" }
        let inner = nestedEntry(Array(path.dropFirst()), value: value, depth: depth + 1)
        return "\(string(path[0])): {\n\(indent(depth + 1))\(inner)\n\(indent(depth))}"
    }

    private static func indent(_ depth: Int) -> String {
        String(repeating: "    ", count: depth)
    }
}

/// Minimal JSON walker that reports where object members sit in the raw bytes, so a file can be
/// edited in place. Assumes well-formed input. From PhemeMurmur.
struct JSONScanner {
    struct Member {
        let key: String
        let keyStart: Int
        let value: Range<Int>
    }

    let bytes: [UInt8]

    func skipWhitespace(_ start: Int) -> Int {
        var i = start
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        return i
    }

    /// The members of the object whose `{` is at `start`, or nil if there is no object there.
    func members(ofObjectAt start: Int) -> [Member]? {
        guard start < bytes.count, bytes[start] == UInt8(ascii: "{") else { return nil }
        var members: [Member] = []
        var i = skipWhitespace(start + 1)
        while i < bytes.count, bytes[i] == UInt8(ascii: "\"") {
            let keyEnd = endOfValue(at: i)
            let key = (try? JSONDecoder().decode(String.self, from: Data(bytes[i..<keyEnd]))) ?? ""
            let colon = skipWhitespace(keyEnd)
            guard colon < bytes.count, bytes[colon] == UInt8(ascii: ":") else { break }
            let valueStart = skipWhitespace(colon + 1)
            let valueEnd = endOfValue(at: valueStart)
            members.append(Member(key: key, keyStart: i, value: valueStart..<valueEnd))
            let next = skipWhitespace(valueEnd)
            guard next < bytes.count, bytes[next] == UInt8(ascii: ",") else { break }
            i = skipWhitespace(next + 1)
        }
        return members
    }

    /// The index just past the string, object, array, or literal starting at `start`.
    func endOfValue(at start: Int) -> Int {
        var depth = 0
        var i = start
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: "\""):
                i += 1
                while i < bytes.count, bytes[i] != UInt8(ascii: "\"") {
                    i += bytes[i] == UInt8(ascii: "\\") ? 2 : 1
                }
                i = min(i + 1, bytes.count)
                if depth == 0 { return i }
                continue
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 { return i }
                depth -= 1
                if depth == 0 { return i + 1 }
            case UInt8(ascii: ","), 0x20, 0x09, 0x0A, 0x0D:
                if depth == 0 { return i }
            default:
                break
            }
            i += 1
        }
        return bytes.count
    }
}
