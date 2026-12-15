/// The five variants follow the order in Emoji.tones.
enum SkinTone: Int, CaseIterable, Sendable {
    case none, light, mediumLight, medium, mediumDark, dark

    /// Change this value and rebuild to use another tone throughout the picker.
    static let defaultTone: SkinTone = .none
    static let variantCount = allCases.count - 1
}

extension Emoji {
    /// Used for display and output. Pins, keywords and usage always use the base emoji.
    public var displaySymbol: String {
        let tone = SkinTone.defaultTone
        guard tone != .none, let tones else { return emoji }
        return tones[tone.rawValue - 1]
    }
}
