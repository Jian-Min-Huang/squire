import AppKit
import SnippetCore
import SquireKit

/// Snippets in the Clipboard & Snippets panel. Under All, the panel opens with only the pinned
/// ones (above pinned clipboard items); typing lists the best matches above the clipboard
/// history. The Snippets filter lists them all.
@MainActor
final class SnippetListSource: ListSource {
    static let filter = ListFilter(id: "snippets", title: "Snippets")
    /// Matches shown under All; Tab to the Snippets filter shows the rest.
    static let mixedLimit = 5

    private unowned let feature: SnippetFeature

    init(feature: SnippetFeature) {
        self.feature = feature
    }

    var filters: [ListFilter] { [Self.filter] }

    private var snippets: [Snippet] { feature.library.value.snippets }

    private func snippet(_ id: String) -> Snippet? {
        feature.library.value.snippet(id: id)
    }

    func panelWillShow() {
        feature.reloadIfChangedOnDisk()
    }

    func sections(query: String, filter: ListFilter) -> [ListSection] {
        let usage = feature.usage.value
        let isBlank = TextNormalizer.queryTokens(query).isEmpty
        switch filter {
        case .all where isBlank, .pinned:
            let pinned = SnippetSearch.search(query, in: snippets.filter(\.pinned), usage: usage)
            return [ListSection(id: "pinned", title: "Pinned", items: pinned.map(listItem))]
        case .all:
            let matches = SnippetSearch.search(query, in: snippets, usage: usage)
            let shown = matches.prefix(Self.mixedLimit)
            return [ListSection(
                id: "snippets",
                title: "Snippets",
                items: shown.map(listItem),
                total: matches.count > shown.count ? matches.count : nil
            )]
        case Self.filter:
            let matches = SnippetSearch.search(query, in: snippets, usage: usage)
            return [ListSection(id: "snippets", title: "Snippets", items: matches.map(listItem))]
        default:
            return []
        }
    }

    private func listItem(_ snippet: Snippet) -> ListItem {
        ListItem(
            id: snippet.id,
            title: snippet.name,
            icon: .symbol("text.quote"),
            accessory: snippet.keyword.isEmpty ? nil : snippet.keyword,
            accessoryStyle: .tag
        )
    }

    func detail(for itemID: String) -> DetailContent? {
        guard let snippet = snippet(itemID) else { return nil }
        let usage = feature.usage.value
        let count = usage.useCount[snippet.id] ?? 0
        var metadata: [(String, String)] = [
            ("Name", snippet.name),
            ("Keyword", snippet.keyword.isEmpty ? "None" : snippet.keyword),
            ("Times Used", count.formatted()),
        ]
        if let last = usage.lastUsed[snippet.id] {
            metadata.append(("Last Used", RelativeTime.full(last)))
        }
        if snippet.modified > 0 {
            metadata.append(("Modified", RelativeTime.full(snippet.modified)))
        }
        return DetailContent(preview: .text(snippet.text), metadata: metadata)
    }

    func actions(for itemID: String, context: PanelContext) -> [[ItemAction]] {
        guard let snippet = snippet(itemID) else { return [] }
        let feature = feature
        let pair = PasteActions.pair(context: context, paste: { feature.paste(snippet) }, copy: { feature.copy(snippet) })
        let edit = [
            ItemAction(title: "Edit Snippet…", shortcut: .character("e", .command), closesPanel: true) {
                feature.openEditor(editing: snippet)
            },
            ItemAction(title: "Duplicate Snippet", shortcut: .character("d", .command)) {
                feature.duplicate(snippet)
            },
        ]
        let manage = [
            ItemAction(title: snippet.pinned ? "Unpin" : "Pin", shortcut: .character("p", [.shift, .command])) {
                feature.togglePin(snippet.id)
            },
            ItemAction(
                title: "Delete Snippet",
                shortcut: .character("x", .control),
                confirmation: "Delete the snippet “\(snippet.name)”? Press ⌃X again to confirm."
            ) {
                feature.delete(snippet.id)
            },
        ]
        return [pair, edit, manage]
    }

    func panelActions(context: PanelContext) -> [ItemAction] {
        let feature = feature
        return [ItemAction(title: "Create Snippet…", shortcut: .character("n", .command), closesPanel: true) {
            feature.openEditor()
        }]
    }

    func emptyMessage(query: String, filter: ListFilter) -> String? {
        guard filter == Self.filter else { return nil }
        if !snippets.isEmpty { return nil }
        return "No snippets yet. Press ⌘N to create one, or use Import from Alfred in the menu bar."
    }
}
