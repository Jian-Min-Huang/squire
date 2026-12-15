import Foundation

public enum GridDirection: Sendable {
    case left, right, up, down
}

/// Arrow-key movement through a grid whose sections each start on a new row, addressed by one
/// flat index across all sections (section 0's items, then section 1's, …).
public struct GridNavigation: Sendable {
    public let sectionSizes: [Int]
    public static let columns = 8

    public init(sectionSizes: [Int]) {
        self.sectionSizes = sectionSizes
    }

    public var itemCount: Int { sectionSizes.reduce(0, +) }

    /// The index the selection moves to. Left/right step through the flat order, crossing
    /// sections. Up/down keep the column; past a section's edge they land in the nearest row of
    /// the neighbouring section, and on a shorter row they stop at its last item.
    public func move(from index: Int, _ direction: GridDirection) -> Int {
        let total = itemCount
        guard total > 0 else { return 0 }
        let index = min(max(index, 0), total - 1)

        switch direction {
        case .left:
            return max(index - 1, 0)
        case .right:
            return min(index + 1, total - 1)
        case .up, .down:
            break
        }

        guard let (section, start) = locate(index) else { return index }
        let size = sectionSizes[section]
        let position = index - start
        let columns = Self.columns
        let column = position % columns

        if direction == .down {
            if position + columns < size { return index + columns }
            if position / columns < (size - 1) / columns { return start + size - 1 }
            var nextStart = start + size
            for next in (section + 1)..<sectionSizes.count {
                let nextSize = sectionSizes[next]
                if nextSize > 0 { return nextStart + min(column, nextSize - 1) }
                nextStart += nextSize
            }
            return index
        }

        if position >= columns { return index - columns }
        var previousEnd = start
        for previous in stride(from: section - 1, through: 0, by: -1) {
            let previousSize = sectionSizes[previous]
            let previousStart = previousEnd - previousSize
            if previousSize > 0 {
                let lastRowStart = (previousSize - 1) / columns * columns
                return previousStart + min(lastRowStart + column, previousSize - 1)
            }
            previousEnd = previousStart
        }
        return index
    }

    /// The section holding flat `index`, and the flat index of that section's first item.
    public func locate(_ index: Int) -> (section: Int, start: Int)? {
        var start = 0
        for (section, size) in sectionSizes.enumerated() {
            if index < start + size { return (section, start) }
            start += size
        }
        return nil
    }
}
