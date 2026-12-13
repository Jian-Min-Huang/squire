import Foundation

/// What Return does on a picked item in any Squire panel; Cmd+Return does the other one.
public enum PrimaryAction: String, CaseIterable, Decodable, Sendable {
    case paste
    case copy

    public init(from decoder: Decoder) throws {
        self = try decoder.decodeCase(of: Self.self)
    }

    public var displayName: String {
        switch self {
        case .paste: return "Paste to Active App"
        case .copy:  return "Copy to Clipboard"
        }
    }

    public var other: PrimaryAction {
        self == .paste ? .copy : .paste
    }
}
