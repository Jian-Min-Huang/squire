import AppKit
import SquireKit

/// What a list panel can narrow its results to. `all` and `pinned` are shared by every source;
/// sources add their own (Snippets, Text, Images…).
struct ListFilter: Equatable {
    let id: String
    let title: String

    static let all = ListFilter(id: "all", title: "All")
    static let pinned = ListFilter(id: "pinned", title: "Pinned")
}

enum ListIcon {
    case symbol(String)
    case image(NSImage)
    case color(NSColor)
    case app(bundleID: String?)
    case file(path: String)
}

struct ListItem {
    enum AccessoryStyle {
        case plain
        /// Drawn as a small rounded tag, for snippet keywords.
        case tag
    }

    /// Unique within its source.
    let id: String
    let title: String
    let icon: ListIcon
    var accessory: String?
    var accessoryStyle: AccessoryStyle = .plain
}

/// A titled run of rows. Sections with the same `id` from different sources are merged, in
/// source order, so pinned snippets and pinned clipboard items share one "Pinned" section.
struct ListSection {
    let id: String
    let title: String
    var items: [ListItem]
    /// Shown as "5 of 12" when only some matches are listed.
    var total: Int?
}

enum DetailPreview {
    case text(String)
    case image(NSImage?)
    case color(NSColor, label: String)
}

/// The right-hand pane: a preview and labelled facts.
struct DetailContent {
    var preview: DetailPreview
    var metadata: [(label: String, value: String)]
}

/// Something the user can do to an item: from the ⌘K menu or its shortcut. In an item's action
/// list, the first is Return's action and the second ⌘Return's.
struct ItemAction {
    let title: String
    var shortcut: KeyShortcut?
    var isEnabled = true
    /// Hide the panel before running, so focus is back in the target app (paste, open, edit).
    var closesPanel = false
    /// Asks for a second press first, showing this in the footer (deleting).
    var confirmation: String?
    let run: @MainActor () -> Void
}

/// What sources need to word and wire their actions, captured when the panel opens.
struct PanelContext {
    var primaryAction: PrimaryAction = .paste
    var canPaste = true
    /// The app that will receive a paste: the one in front when the panel opened.
    var targetAppName: String?
}

/// One kind of thing a list panel shows. Clipboard history and snippets are two sources of the
/// same panel; another feature with list-like content becomes another source.
@MainActor
protocol ListSource: AnyObject {
    /// Filters this source adds to the panel's menu, after All and Pinned.
    var filters: [ListFilter] { get }
    /// Called every time the panel opens: a chance to pick up changes on disk.
    func panelWillShow()
    /// Empty `query` and `.all` is what the panel shows when it opens. Return no sections for a
    /// filter this source doesn't serve.
    func sections(query: String, filter: ListFilter) -> [ListSection]
    func detail(for itemID: String) -> DetailContent?
    /// Grouped for the ⌘K menu; the first two are Return and ⌘Return.
    func actions(for itemID: String, context: PanelContext) -> [[ItemAction]]
    /// Available whatever is selected, e.g. Create Snippet.
    func panelActions(context: PanelContext) -> [ItemAction]
    /// What an empty list says under this filter, if this source has something better than
    /// "No Results".
    func emptyMessage(query: String, filter: ListFilter) -> String?
}

extension ListSource {
    func panelActions(context: PanelContext) -> [ItemAction] { [] }
    func emptyMessage(query: String, filter: ListFilter) -> String? { nil }
}

@MainActor
enum PasteActions {
    /// Paste and Copy, ordered by the primary action, with ↵ and ⌘↵. Without Accessibility,
    /// Paste copies and asks for the permission.
    static func pair(
        context: PanelContext,
        paste: @escaping @MainActor () -> Void,
        copy: @escaping @MainActor () -> Void
    ) -> [ItemAction] {
        let pasteTitle = context.canPaste
            ? "Paste to \(context.targetAppName ?? "Active App")"
            : "Copy to Clipboard"
        let copyInstead: @MainActor () -> Void = {
            copy()
            PasteService.onPasteWithoutPermission?()
        }
        let pasteAction = ItemAction(title: pasteTitle, closesPanel: true, run: context.canPaste ? paste : copyInstead)
        let copyAction = ItemAction(title: "Copy to Clipboard", closesPanel: true, run: copy)
        var (first, second) = context.primaryAction == .paste ? (pasteAction, copyAction) : (copyAction, pasteAction)
        first.shortcut = KeyShortcut(.returnKey)
        second.shortcut = KeyShortcut(.returnKey, .command)
        return [first, second]
    }
}
