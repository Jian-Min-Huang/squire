import Foundation

/// Short ages for list rows ("now", "5m", "3h", "2d", "6w") and full dates for detail panes.
public enum RelativeTime {
    public static func compact(since date: TimeInterval, now: TimeInterval) -> String {
        let seconds = max(0, now - date)
        switch seconds {
        case ..<60:            return "now"
        case ..<3600:          return "\(Int(seconds / 60))m"
        case ..<86_400:        return "\(Int(seconds / 3600))h"
        case ..<(7 * 86_400):  return "\(Int(seconds / 86_400))d"
        case ..<(365 * 86_400): return "\(Int(seconds / (7 * 86_400)))w"
        default:               return "\(Int(seconds / (365 * 86_400)))y"
        }
    }

    /// "Today 14:05", "Yesterday 09:12" or a medium date with the time, in the user's locale.
    public static func full(_ date: TimeInterval, now: Date = Date(), calendar: Calendar = .current) -> String {
        let value = Date(timeIntervalSince1970: date)
        let time = value.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(value, inSameDayAs: now) {
            return "Today \(time)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(value, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        return value.formatted(date: .abbreviated, time: .shortened)
    }
}
