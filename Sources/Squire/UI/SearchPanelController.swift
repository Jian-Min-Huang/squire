import AppKit
import SquireKit

/// A list-and-detail panel over several `ListSource`s: search field and filter menu on top,
/// merged results on the left, the selected item's preview and facts on the right, key hints in
/// the footer.
///
/// The search field keeps keyboard focus. Arrows, Return, Esc and Tab reach the list through the
/// field's `doCommandBy`, which an input method (Zhuyin, Pinyin…) sees first, so composing Chinese
/// still works; ⌘ and ⌃ shortcuts come from the panel. As in EmojiPicker.
@MainActor
final class SearchPanelController: NSViewController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let panelSize = NSSize(width: 780, height: 480)
    private static let listWidth: CGFloat = 310

    private enum Row {
        case header(title: String, count: String)
        case item(ListItem, source: Int)
    }

    /// Hide the panel.
    var onDismiss: (() -> Void)?
    /// A standing note for the footer's left side (e.g. "Clipboard recording paused").
    var footerStatus: (() -> String?)?

    private let sources: [ListSource]
    private let placeholder: String
    private let filters: [ListFilter]
    /// Indexes in `filters` that begin a group, shown after a separator in the filter menu.
    private let filterGroupStarts: Set<Int>
    private var filter = ListFilter.all
    private var context = PanelContext()
    private var rows: [Row] = []
    private var selectedRow: Int?
    /// The action waiting for its confirming second press, by `actionKey`.
    private var pendingConfirmation: String?
    private var messageTask: Task<Void, Never>?
    private var menuActions: [(action: ItemAction, key: String)] = []

    private let searchField = NSTextField()
    private let filterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let tableView = PassiveTableView()
    private let scrollView = NSScrollView()
    private let detailView = DetailView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let messageLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")

    init(sources: [ListSource], placeholder: String) {
        self.sources = sources
        self.placeholder = placeholder
        // All, then each source's filters (Snippets is one Tab away), then Pinned (one ⇧Tab away).
        let groups = [[ListFilter.all]] + sources.map(\.filters).filter { !$0.isEmpty } + [[ListFilter.pinned]]
        var starts = Set<Int>()
        var offset = 0
        for group in groups {
            if offset > 0 { starts.insert(offset) }
            offset += group.count
        }
        self.filters = groups.flatMap { $0 }
        self.filterGroupStarts = starts
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Layout

    override func loadView() {
        let root = PanelStyle.makeBackground(size: Self.panelSize)

        searchField.placeholderString = placeholder
        searchField.font = .systemFont(ofSize: 20)
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.delegate = self

        for (index, choice) in filters.enumerated() {
            if filterGroupStarts.contains(index) {
                filterPopup.menu?.addItem(.separator())
            }
            let item = NSMenuItem(title: choice.title, action: nil, keyEquivalent: "")
            item.tag = index
            filterPopup.menu?.addItem(item)
        }
        filterPopup.target = self
        filterPopup.action = #selector(filterChanged)
        filterPopup.refusesFirstResponder = true
        filterPopup.toolTip = "Filter (⌘P, Tab)"

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.intercellSpacing = .zero
        tableView.selectionHighlightStyle = .none
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableClicked)
        tableView.doubleAction = #selector(tableDoubleClicked)
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        messageLabel.font = .systemFont(ofSize: 12)
        messageLabel.lineBreakMode = .byTruncatingTail
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingHead
        hintLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let topSeparator = PanelStyle.separator()
        let bottomSeparator = PanelStyle.separator()
        let middleSeparator = PanelStyle.separator()

        for view in [searchField, filterPopup, scrollView, detailView, emptyLabel, messageLabel, hintLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        for view in [topSeparator, bottomSeparator, middleSeparator] {
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            searchField.centerYAnchor.constraint(equalTo: root.topAnchor, constant: 30),
            searchField.trailingAnchor.constraint(equalTo: filterPopup.leadingAnchor, constant: -12),

            filterPopup.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            filterPopup.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            filterPopup.widthAnchor.constraint(equalToConstant: 140),

            topSeparator.topAnchor.constraint(equalTo: root.topAnchor, constant: 60),
            topSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.widthAnchor.constraint(equalToConstant: Self.listWidth),
            scrollView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor, constant: -4),

            middleSeparator.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            middleSeparator.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),
            middleSeparator.leadingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            middleSeparator.widthAnchor.constraint(equalToConstant: 1),

            detailView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            detailView.leadingAnchor.constraint(equalTo: middleSeparator.trailingAnchor),
            detailView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detailView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),

            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -24),

            bottomSeparator.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -40),
            bottomSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomSeparator.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            messageLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            messageLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: hintLabel.leadingAnchor, constant: -16),
            hintLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            hintLabel.centerYAnchor.constraint(equalTo: messageLabel.centerYAnchor),
        ])

        view = root
    }

    // MARK: - Showing

    /// Starts fresh each time the panel opens: empty query, the given filter, first item selected.
    func prepareForShow(filter filterID: String?, context: PanelContext) {
        self.context = context
        for source in sources {
            source.panelWillShow()
        }
        searchField.stringValue = ""
        filter = filters.first { $0.id == filterID } ?? .all
        filterPopup.selectItem(withTag: filters.firstIndex(of: filter) ?? 0)
        pendingConfirmation = nil
        clearMessage()
        reload()
        focusSearchField()
    }

    private func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        // Becoming first responder selects the whole query; put the caret at the end instead.
        if let editor = searchField.currentEditor() {
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        }
    }

    // MARK: - Content

    /// Rebuilds the list. `keepingSelection` stays on the same item when it is still listed (after
    /// pinning, say), or else near the same position.
    func reload(keepingSelection: Bool = false) {
        let previousKey = keepingSelection ? selectionKey : nil
        let previousRow = selectedRow
        let query = searchField.stringValue

        var merged: [(id: String, title: String, items: [(ListItem, Int)], total: Int?)] = []
        for (index, source) in sources.enumerated() {
            for section in source.sections(query: query, filter: filter) where !section.items.isEmpty {
                let items = section.items.map { ($0, index) }
                if let existing = merged.firstIndex(where: { $0.id == section.id }) {
                    merged[existing].items += items
                    merged[existing].total = nil
                } else {
                    merged.append((section.id, section.title, items, section.total))
                }
            }
        }
        rows = []
        for section in merged {
            let count = section.total.map { "\(section.items.count) of \($0)" } ?? "\(section.items.count)"
            rows.append(.header(title: section.title, count: count))
            rows += section.items.map { Row.item($0.0, source: $0.1) }
        }

        var target = previousKey.flatMap { key in rows.indices.first { self.key(of: $0) == key } }
        if target == nil, keepingSelection, let previousRow {
            target = nearestItemRow(to: previousRow)
        }
        selectedRow = target ?? itemRows.first
        tableView.reloadData()
        if keepingSelection, let selectedRow {
            tableView.scrollRowToVisible(selectedRow)
        } else {
            tableView.scrollRowToVisible(0)
        }

        emptyLabel.isHidden = !rows.isEmpty
        if rows.isEmpty {
            emptyLabel.stringValue = sources.lazy.compactMap { $0.emptyMessage(query: query, filter: self.filter) }.first
                ?? "No Results"
        }
        selectionDidChange()
    }

    private var itemRows: [Int] {
        rows.indices.filter { if case .item = rows[$0] { return true } else { return false } }
    }

    private func nearestItemRow(to row: Int) -> Int? {
        let items = itemRows
        return items.first { $0 >= row } ?? items.last
    }

    private func key(of row: Int) -> String? {
        guard rows.indices.contains(row), case let .item(item, source) = rows[row] else { return nil }
        return "\(source):\(item.id)"
    }

    private var selectionKey: String? {
        selectedRow.flatMap(key(of:))
    }

    private var selection: (item: ListItem, source: ListSource)? {
        guard let selectedRow, rows.indices.contains(selectedRow), case let .item(item, source) = rows[selectedRow]
        else { return nil }
        return (item, sources[source])
    }

    private func select(_ row: Int?) {
        guard row != selectedRow else { return }
        if let old = selectedRow, let view = tableView.rowView(atRow: old, makeIfNecessary: false) as? ListRowView {
            view.isCurrent = false
        }
        selectedRow = row
        if let row {
            (tableView.rowView(atRow: row, makeIfNecessary: false) as? ListRowView)?.isCurrent = true
            // Keep the first section's header in sight when going back to the top.
            tableView.scrollRowToVisible(row == itemRows.first ? 0 : row)
            tableView.scrollRowToVisible(row)
        }
        pendingConfirmation = nil
        selectionDidChange()
    }

    private func move(by delta: Int) {
        let items = itemRows
        guard !items.isEmpty else { return }
        guard let current = selectedRow, let position = items.firstIndex(of: current) else {
            select(items.first)
            return
        }
        select(items[max(0, min(items.count - 1, position + delta))])
    }

    private func selectionDidChange() {
        if let selection {
            detailView.configure(selection.source.detail(for: selection.item.id))
        } else {
            detailView.configure(nil)
        }
        updateHints()
        if pendingConfirmation == nil, messageTask == nil {
            showStatus()
        }
    }

    // MARK: - Actions

    private var actionGroups: [[ItemAction]] {
        guard let selection else { return [] }
        return selection.source.actions(for: selection.item.id, context: context)
    }

    private var panelActions: [ItemAction] {
        sources.flatMap { $0.panelActions(context: context) }
    }

    private func updateHints() {
        var parts: [String] = []
        if let pair = actionGroups.first {
            for (index, action) in pair.prefix(2).enumerated() {
                guard let shortcut = action.shortcut else { continue }
                if index == 1, action.title == pair[0].title { continue }
                parts.append("\(action.title) \(shortcut.displayString)")
            }
        }
        parts.append("Actions ⌘K")
        hintLabel.stringValue = parts.joined(separator: "    ")
    }

    /// Runs `action`, asking for a second press first when it wants confirmation. `key` tells
    /// presses of the same action apart.
    private func trigger(_ action: ItemAction, key: String) {
        guard action.isEnabled else {
            NSSound.beep()
            return
        }
        let fullKey = "\(selectionKey ?? "-")|\(key)"
        if let confirmation = action.confirmation, pendingConfirmation != fullKey {
            pendingConfirmation = fullKey
            showMessage(confirmation, color: .systemOrange) { [weak self] in
                self?.pendingConfirmation = nil
            }
            return
        }
        pendingConfirmation = nil
        clearMessage()
        if action.closesPanel {
            onDismiss?()
            action.run()
        } else {
            action.run()
            reload(keepingSelection: true)
        }
    }

    private func runPrimary() {
        guard let primary = actionGroups.first?.first else {
            NSSound.beep()
            return
        }
        trigger(primary, key: "0.0")
    }

    /// ⌘1…⌘9: the nth item in the list, as in Alfred's clipboard viewer.
    private func runPrimary(onItem number: Int) {
        let items = itemRows
        guard items.indices.contains(number - 1) else {
            NSSound.beep()
            return
        }
        select(items[number - 1])
        runPrimary()
    }

    /// ⌘ and ⌃ shortcuts, from the panel. Returns whether one was handled.
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.intersection([.command, .control]).isEmpty else { return false }
        if KeyShortcut.character("k", .command).matches(event) {
            showActionsMenu()
            return true
        }
        if KeyShortcut.character("p", .command).matches(event) {
            filterPopup.performClick(nil)
            return true
        }
        for number in 1...9 where KeyShortcut.character(Character("\(number)"), .command).matches(event) {
            runPrimary(onItem: number)
            return true
        }
        for (groupIndex, group) in actionGroups.enumerated() {
            for (index, action) in group.enumerated() where action.shortcut?.matches(event) == true {
                trigger(action, key: "\(groupIndex).\(index)")
                return true
            }
        }
        for action in panelActions where action.shortcut?.matches(event) == true {
            trigger(action, key: "panel.\(action.title)")
            return true
        }
        return false
    }

    /// ⌘K: every action for the selected item, then the panel's own, with their shortcuts.
    private func showActionsMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menuActions = []
        if let selection {
            let title = selection.item.title.count > 50 ? String(selection.item.title.prefix(49)) + "…" : selection.item.title
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())
        }
        func add(_ action: ItemAction, key: String) {
            let item = NSMenuItem(title: action.title, action: #selector(runMenuAction(_:)), keyEquivalent: action.shortcut?.menuKeyEquivalent ?? "")
            item.keyEquivalentModifierMask = action.shortcut?.modifiers ?? []
            item.target = self
            item.tag = menuActions.count
            item.isEnabled = action.isEnabled
            menuActions.append((action, key))
            menu.addItem(item)
        }
        for (groupIndex, group) in actionGroups.enumerated() {
            if groupIndex > 0 { menu.addItem(.separator()) }
            for (index, action) in group.enumerated() {
                add(action, key: "\(groupIndex).\(index)")
            }
        }
        let general = panelActions
        if !general.isEmpty {
            if !menuActions.isEmpty { menu.addItem(.separator()) }
            for action in general {
                add(action, key: "panel.\(action.title)")
            }
        }
        guard !menuActions.isEmpty else {
            NSSound.beep()
            return
        }
        if let selectedRow, tableView.visibleRect.intersects(tableView.rect(ofRow: selectedRow)) {
            let rect = tableView.rect(ofRow: selectedRow)
            // The table view is flipped, so maxY is the row's bottom edge.
            menu.popUp(positioning: nil, at: NSPoint(x: rect.minX + 40, y: rect.maxY), in: tableView)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: Self.listWidth - 60, y: 44), in: view)
        }
    }

    @objc private func runMenuAction(_ sender: NSMenuItem) {
        guard menuActions.indices.contains(sender.tag) else { return }
        let entry = menuActions[sender.tag]
        trigger(entry.action, key: entry.key)
    }

    // MARK: - Footer

    private func showMessage(_ text: String, color: NSColor, then: (() -> Void)? = nil) {
        messageTask?.cancel()
        messageLabel.stringValue = text
        messageLabel.textColor = color
        messageTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.messageTask = nil
            then?()
            self.showStatus()
        }
    }

    private func clearMessage() {
        messageTask?.cancel()
        messageTask = nil
        showStatus()
    }

    private func showStatus() {
        messageLabel.stringValue = footerStatus?() ?? ""
        messageLabel.textColor = .secondaryLabelColor
    }

    // MARK: - Filter

    @objc private func filterChanged() {
        let index = filterPopup.selectedItem?.tag ?? 0
        filter = filters.indices.contains(index) ? filters[index] : .all
        reload()
        focusSearchField()
    }

    private func cycleFilter(by delta: Int) {
        let index = filters.firstIndex(of: filter) ?? 0
        let next = (index + delta + filters.count) % filters.count
        filter = filters[next]
        filterPopup.selectItem(withTag: next)
        reload()
    }

    // MARK: - Mouse

    @objc private func tableClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row), case .item = rows[row] else { return }
        select(row)
    }

    @objc private func tableDoubleClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row), case .item = rows[row] else { return }
        select(row)
        runPrimary()
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        // While an input method is composing, the field holds unconverted Zhuyin/Pinyin; wait for the commit.
        if let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView, editor.hasMarkedText() {
            return
        }
        pendingConfirmation = nil
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            move(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            move(by: 1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)):
            move(by: -visibleItemCount)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)):
            move(by: visibleItemCount)
        case #selector(NSResponder.moveToBeginningOfDocument(_:)), #selector(NSResponder.scrollToBeginningOfDocument(_:)):
            select(itemRows.first)
        case #selector(NSResponder.moveToEndOfDocument(_:)), #selector(NSResponder.scrollToEndOfDocument(_:)):
            select(itemRows.last)
        case #selector(NSResponder.insertNewline(_:)):
            runPrimary()
        case #selector(NSResponder.insertTab(_:)):
            cycleFilter(by: 1)
        case #selector(NSResponder.insertBacktab(_:)):
            cycleFilter(by: -1)
        case #selector(NSResponder.cancelOperation(_:)):
            if pendingConfirmation != nil {
                pendingConfirmation = nil
                clearMessage()
            } else if !searchField.stringValue.isEmpty {
                searchField.stringValue = ""
                reload()
            } else {
                onDismiss?()
            }
        default:
            return false
        }
        return true
    }

    private var visibleItemCount: Int {
        max(1, Int(scrollView.contentView.bounds.height / 38) - 1)
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { return row == 0 ? 26 : 32 }
        return 38
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        false
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = ListRowView()
        view.isCurrent = row == selectedRow
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case let .header(title, count):
            let view = tableView.makeView(withIdentifier: ListHeaderView.identifier, owner: nil) as? ListHeaderView ?? ListHeaderView()
            view.configure(title: title, count: count)
            return view
        case let .item(item, _):
            let view = tableView.makeView(withIdentifier: ListCellView.identifier, owner: nil) as? ListCellView ?? ListCellView()
            view.configure(item, icon: ListIconRenderer.image(for: item.icon))
            return view
        }
    }
}
