import Foundation

/// Frequency + recency ranking kept as a single number per item: the date (seconds since 1970) at
/// which its score has decayed, or will decay, to 1.
///
/// The score at time `now` is `e^(λ·(date − now))` and halves every `halfLife`, so sorting by the
/// stored date, newest first, is the same as sorting by the current score. Nothing needs
/// re-decaying in the background. From EmojiPicker (Mozilla's "frecency as a date").
public enum Frecency {
    public static let halfLife: TimeInterval = 7 * 24 * 3600

    private static var lambda: Double { log(2) / halfLife }

    /// The score that `date` stands for at `now`.
    public static func score(date: TimeInterval, now: TimeInterval) -> Double {
        exp(lambda * (date - now))
    }

    /// The new date after one more use at `now`: the current score plus one, stored as a date.
    public static func uprank(_ date: TimeInterval?, now: TimeInterval) -> TimeInterval {
        let current = date.map { score(date: $0, now: now) } ?? 0
        return now + log(current + 1) / lambda
    }
}
