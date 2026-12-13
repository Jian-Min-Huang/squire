import AppKit
import ClipboardCore
import SquireKit

/// Clipboard history in the Clipboard & Snippets panel: pinned items, then everything else, most
/// recently copied first.
@MainActor
final class ClipboardListSource: ListSource {
    static let kindFilters: [(filter: ListFilter, kind: ClipboardKind)] = [
        (ListFilter(id: "clipboard.text", title: "Text"), .text),
        (ListFilter(id: "clipboard.image", title: "Images"), .image),
        (ListFilter(id: "clipboard.file", title: "Files"), .file),
        (ListFilter(id: "clipboard.link", title: "Links"), .link),
        (ListFilter(id: "clipboard.color", title: "Colors"), .color),
    ]

    private unowned let feature: ClipboardFeature
    private let index = ClipboardSearchIndex()
    /// List titles by item id; an item's content never changes.
    private var titles: [String: String] = [:]

    init(feature: ClipboardFeature) {
        self.feature = feature
    }

    var filters: [ListFilter] { Self.kindFilters.map(\.filter) }

    private var items: [ClipboardItem] { feature.store.value.items }

    private func item(_ id: String) -> ClipboardItem? {
        feature.store.value.item(id: id)
    }

    func panelWillShow() {
        let ids = Set(items.map(\.id))
        index.retain(ids: ids)
        titles = titles.filter { ids.contains($0.key) }
    }

    func sections(query: String, filter: ListFilter) -> [ListSection] {
        let clipboardFilter: ClipboardFilter
        switch filter {
        case .all:    clipboardFilter = .all
        case .pinned: clipboardFilter = .pinned
        default:
            guard let kind = Self.kindFilters.first(where: { $0.filter == filter })?.kind else { return [] }
            clipboardFilter = .kind(kind)
        }
        let matches = index.search(query, filter: clipboardFilter, in: items)
        let pinned = matches.filter(\.pinned).map(listItem)
        if filter == .pinned {
            return [ListSection(id: "pinned", title: "Pinned", items: pinned)]
        }
        let rest = matches.filter { !$0.pinned }.map(listItem)
        if filter == .all, TextNormalizer.queryTokens(query).isEmpty {
            return [
                ListSection(id: "pinned", title: "Pinned", items: pinned),
                ListSection(id: "clipboard", title: "Clipboard History", items: rest),
            ]
        }
        return [ListSection(id: "clipboard", title: "Clipboard History", items: pinned + rest)]
    }

    private func listItem(_ item: ClipboardItem) -> ListItem {
        let age = RelativeTime.compact(since: item.lastCopied, now: Date().timeIntervalSince1970)
        return ListItem(id: item.id, title: title(of: item), icon: icon(of: item), accessory: age)
    }

    private func title(of item: ClipboardItem) -> String {
        if let cached = titles[item.id] { return cached }
        let title: String
        switch item.content {
        case .text(let text):
            title = ContentClassifier.title(of: text)
        case .image(let image):
            title = "Image (\(image.width)×\(image.height))"
        case .files(let paths):
            let names = paths.map { ($0 as NSString).lastPathComponent }
            title = names.count == 1 ? names[0] : "\(names.count) Files: \(names.joined(separator: ", "))"
        }
        titles[item.id] = title
        return title
    }

    private func icon(of item: ClipboardItem) -> ListIcon {
        switch item.kind {
        case .color:
            return .color(Self.color(of: item) ?? .clear)
        case .image:
            if case .image(let image) = item.content, let thumbnail = feature.images.thumbnail(for: image.file) {
                return .image(thumbnail)
            }
            return .symbol("photo")
        case .file:
            if case .files(let paths) = item.content, let first = paths.first {
                return .file(path: first)
            }
            return .symbol("doc")
        case .text, .link:
            return .app(bundleID: item.sourceApp?.bundleID)
        }
    }

    private static func color(of item: ClipboardItem) -> NSColor? {
        guard let text = item.content.text, let rgba = ContentClassifier.hexColor(text) else { return nil }
        return NSColor(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
    }

    // MARK: - Detail

    func detail(for itemID: String) -> DetailContent? {
        guard let item = item(itemID) else { return nil }
        var metadata: [(String, String)] = [("Application", item.sourceApp?.name ?? "Squire")]
        let preview: DetailPreview
        switch item.content {
        case .text(let text):
            if item.kind == .color, let color = Self.color(of: item), let rgba = ContentClassifier.hexColor(text) {
                let rgb = "rgb(\(Int(rgba.red * 255)), \(Int(rgba.green * 255)), \(Int(rgba.blue * 255)))"
                preview = .color(color, label: "\(text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())   \(rgb)")
            } else {
                preview = .text(text)
            }
            metadata.append(("Content Type", item.kind.displayName))
            if item.kind != .color {
                metadata.append(("Characters", text.count.formatted()))
            }
            // Counting words in a very long text would hold up the selection.
            if item.kind != .color, text.utf8.count <= 200_000 {
                let stats = ContentClassifier.stats(of: text)
                metadata.append(("Words", stats.words.formatted()))
                if stats.lines > 1 {
                    metadata.append(("Lines", stats.lines.formatted()))
                }
            }
        case .image(let image):
            preview = .image(feature.images.preview(for: image.file))
            metadata.append(("Content Type", "Image"))
            metadata.append(("Dimensions", "\(image.width) × \(image.height)"))
            metadata.append(("Size", ByteCountFormatter.string(fromByteCount: Int64(image.byteCount), countStyle: .file)))
        case .files(let paths):
            let missing = paths.filter { !FileManager.default.fileExists(atPath: $0) }
            preview = .text(paths.map { missing.contains($0) ? "\($0)  (missing)" : $0 }.joined(separator: "\n"))
            metadata.append(("Content Type", paths.count == 1 ? "File" : "\(paths.count) Files"))
        }
        metadata.append(("Times Copied", item.copyCount.formatted()))
        metadata.append(("Last Copied", RelativeTime.full(item.lastCopied)))
        if item.copyCount > 1 {
            metadata.append(("First Copied", RelativeTime.full(item.firstCopied)))
        }
        return DetailContent(preview: preview, metadata: metadata)
    }

    // MARK: - Actions

    func actions(for itemID: String, context: PanelContext) -> [[ItemAction]] {
        guard let item = item(itemID) else { return [] }
        let feature = feature
        var open: [ItemAction] = []
        switch item.content {
        case .text(let text):
            if item.kind == .link, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                open.append(ItemAction(title: "Open in Browser", shortcut: .character("o", .command), closesPanel: true) {
                    NSWorkspace.shared.open(url)
                })
            }
            open.append(ItemAction(title: "Save as Snippet…", shortcut: .character("s", .command), closesPanel: true) {
                feature.onSaveAsSnippet?(text)
            })
        case .image(let image):
            let url = feature.images.url(for: image.file)
            open.append(ItemAction(title: "Open in Preview", shortcut: .character("o", .command), closesPanel: true) {
                NSWorkspace.shared.open(url)
            })
        case .files(let paths):
            let urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            open.append(ItemAction(title: "Show in Finder", shortcut: .character("o", .command), isEnabled: !urls.isEmpty, closesPanel: true) {
                NSWorkspace.shared.activateFileViewerSelecting(urls)
            })
        }

        let unpinned = items.filter { !$0.pinned }.count
        let manage = [
            ItemAction(title: item.pinned ? "Unpin" : "Pin", shortcut: .character("p", [.shift, .command])) {
                feature.togglePin(item.id)
            },
            ItemAction(title: "Delete", shortcut: .character("x", .control)) {
                feature.delete(item.id)
            },
            ItemAction(
                title: "Delete All Unpinned…",
                shortcut: .character("x", [.control, .shift]),
                isEnabled: unpinned > 0,
                confirmation: "Delete all \(unpinned) unpinned clipboard items? Press ⌃⇧X again to confirm."
            ) {
                feature.deleteAllUnpinned()
            },
        ]
        let pair = PasteActions.pair(context: context, paste: { feature.paste(item) }, copy: { feature.copy(item) })
        return [pair, open, manage]
    }

    func emptyMessage(query: String, filter: ListFilter) -> String? {
        guard TextNormalizer.queryTokens(query).isEmpty else { return nil }
        switch filter {
        case .all:    return "Copy something and it shows up here."
        case .pinned: return "Nothing pinned yet. Press ⇧⌘P to pin the selected item."
        default:      return nil
        }
    }
}
