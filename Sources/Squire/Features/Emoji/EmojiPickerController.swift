import AppKit
import EmojiCore

/// The Emoji & Symbols picker: search field and category menu on top, the emoji grid, and a
/// footer naming the selected emoji (or editing its custom keywords).
///
/// The search field keeps keyboard focus except while keywords are edited; arrows, Return, Tab
/// and Esc reach the grid through the field's `doCommandBy`, which an input method (Zhuyin,
/// Pinyin…) sees first, so composing Chinese still works. ⌘ shortcuts come from the panel, as in
/// the Clipboard & Snippets panel.
@MainActor
final class EmojiPickerController: NSViewController, NSTextFieldDelegate, NSCollectionViewDataSource {
    static let panelSize = NSSize(width: 720, height: 480)
    private static let gridInset: CGFloat = 8

    /// Hide the panel.
    var onDismiss: (() -> Void)?

    private unowned let feature: EmojiFeature
    private let search: EmojiSearch
    private var context = PanelContext()
    private var filter: EmojiFilter = .all
    private var sections: [EmojiSection] = []
    private var sectionStarts: [Int] = []
    private var navigation = GridNavigation(sectionSizes: [])
    private var selectedIndex = 0
    /// The emoji whose custom keywords the footer is editing.
    private var keywordEmoji: Emoji?
    private let menuTracker = ActionMenuTracker()

    private let searchField = NSTextField()
    private let categoryPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let collectionView = PassiveCollectionView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "No Results")
    private let previewLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    private let keywordField = NSTextField()
    private let hintLabel = NSTextField(labelWithString: "")

    init(feature: EmojiFeature, search: EmojiSearch) {
        self.feature = feature
        self.search = search
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var userData: EmojiUserData { feature.userData.value }
    private var usage: EmojiUsage { feature.usage.value }

    // MARK: - Layout

    override func loadView() {
        let root = PanelStyle.makeBackground(size: Self.panelSize)

        searchField.placeholderString = "Search Emoji & Symbols…"
        searchField.font = .systemFont(ofSize: 20)
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.delegate = self

        for (tag, choice) in EmojiFilter.allFilters.enumerated() {
            if choice == .pinned || choice == .category(EmojiCategory.allCases[0]) {
                categoryPopup.menu?.addItem(.separator())
            }
            let item = NSMenuItem(title: choice.title, action: nil, keyEquivalent: "")
            item.tag = tag
            categoryPopup.menu?.addItem(item)
        }
        categoryPopup.target = self
        categoryPopup.action = #selector(categoryChanged)
        categoryPopup.refusesFirstResponder = true
        categoryPopup.toolTip = "Category (⌘P, Tab)"

        let topSeparator = PanelStyle.separator()
        let bottomSeparator = PanelStyle.separator()

        collectionView.collectionViewLayout = makeLayout()
        collectionView.dataSource = self
        collectionView.isSelectable = false
        collectionView.backgroundColors = [.clear]
        collectionView.register(EmojiItem.self, forItemWithIdentifier: EmojiItem.identifier)
        collectionView.register(
            EmojiSectionHeaderView.self,
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: EmojiSectionHeaderView.identifier
        )
        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true

        previewLabel.font = .systemFont(ofSize: 20)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        keywordField.font = .systemFont(ofSize: 13)
        keywordField.bezelStyle = .roundedBezel
        keywordField.usesSingleLineMode = true
        keywordField.cell?.isScrollable = true
        keywordField.delegate = self
        keywordField.isHidden = true
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        for subview in [searchField, categoryPopup, scrollView, emptyLabel,
                        previewLabel, nameLabel, keywordField, hintLabel] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(subview)
        }
        root.addSubview(topSeparator)
        root.addSubview(bottomSeparator)

        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            searchField.centerYAnchor.constraint(equalTo: root.topAnchor, constant: 30),
            searchField.trailingAnchor.constraint(equalTo: categoryPopup.leadingAnchor, constant: -12),

            categoryPopup.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            categoryPopup.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            categoryPopup.widthAnchor.constraint(equalToConstant: 170),

            topSeparator.topAnchor.constraint(equalTo: root.topAnchor, constant: 60),
            topSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.gridInset),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.gridInset),
            scrollView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            bottomSeparator.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -40),
            bottomSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomSeparator.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            previewLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            previewLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            nameLabel.leadingAnchor.constraint(equalTo: previewLabel.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: hintLabel.leadingAnchor, constant: -12),
            keywordField.leadingAnchor.constraint(equalTo: previewLabel.trailingAnchor, constant: 8),
            keywordField.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            keywordField.trailingAnchor.constraint(equalTo: hintLabel.leadingAnchor, constant: -12),
            hintLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            hintLabel.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
        ])

        view = root
        updateHint()
    }

    private func makeLayout() -> NSCollectionViewLayout {
        let fraction = 1.0 / CGFloat(GridNavigation.columns)
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(fraction),
            heightDimension: .fractionalHeight(1)
        ))
        item.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .fractionalWidth(fraction)),
            subitems: [item]
        )
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0)
        let header = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(30)),
            elementKind: NSCollectionView.elementKindSectionHeader,
            alignment: .top
        )
        section.boundarySupplementaryItems = [header]
        return NSCollectionViewCompositionalLayout(section: section)
    }

    // MARK: - State

    /// Starts fresh each time the panel opens: empty query, all categories, first emoji selected.
    func prepareForShow(context: PanelContext) {
        endKeywordEditing(save: false)
        self.context = context
        updateHint()
        searchField.stringValue = ""
        filter = .all
        categoryPopup.selectItem(withTag: 0)
        reload()
        focusSearchField()
    }

    private var query: String {
        searchField.stringValue
    }

    /// Rebuilds the grid. `keepingSelection` stays on the same emoji in the same section when it is
    /// still there (after pinning, say), or else at the same position.
    private func reload(keepingSelection: Bool = false) {
        let previous = keepingSelection ? selectedLocation : nil
        let previousIndex = selectedIndex
        sections = EmojiSectionBuilder.sections(
            for: query,
            filter: filter,
            engine: search,
            context: EmojiSearchContext(userData: userData, usage: usage)
        )
        var start = 0
        sectionStarts = sections.map { section in
            defer { start += section.emojis.count }
            return start
        }
        navigation = GridNavigation(sectionSizes: sections.map(\.emojis.count))
        selectedIndex = 0
        if keepingSelection, navigation.itemCount > 0 {
            selectedIndex = previous.flatMap(index(of:)) ?? min(previousIndex, navigation.itemCount - 1)
        }
        collectionView.reloadData()
        emptyLabel.stringValue = emptyMessage
        emptyLabel.isHidden = !sections.isEmpty
        if keepingSelection, let path = indexPath(for: selectedIndex) {
            collectionView.layoutSubtreeIfNeeded()
            collectionView.scrollToItems(at: [path], scrollPosition: .nearestHorizontalEdge)
        } else if !sections.isEmpty {
            collectionView.scroll(.zero)
        }
        updateFooter()
    }

    private var emptyMessage: String {
        guard EmojiSearch.queryTokens(query).isEmpty else { return "No Results" }
        switch filter {
        case .pinned:         return "No Pinned Emoji. Press ⌘. to pin the selected one."
        case .frequentlyUsed: return "No Frequently Used Emoji Yet"
        default:              return "No Results"
        }
    }

    private func indexPath(for index: Int) -> IndexPath? {
        guard let (section, start) = navigation.locate(index) else { return nil }
        return IndexPath(item: index - start, section: section)
    }

    private var selectedEmoji: Emoji? {
        indexPath(for: selectedIndex).map { sections[$0.section].emojis[$0.item] }
    }

    private var selectedSection: EmojiSection? {
        indexPath(for: selectedIndex).map { sections[$0.section] }
    }

    private var selectedLocation: (sectionID: String, emoji: String)? {
        guard let path = indexPath(for: selectedIndex) else { return nil }
        let section = sections[path.section]
        return (section.id, section.emojis[path.item].emoji)
    }

    private func index(of location: (sectionID: String, emoji: String)) -> Int? {
        guard let section = sections.firstIndex(where: { $0.id == location.sectionID }),
              let item = sections[section].emojis.firstIndex(where: { $0.emoji == location.emoji })
        else { return nil }
        return sectionStarts[section] + item
    }

    private func select(_ index: Int) {
        guard index != selectedIndex else { return }
        if let old = indexPath(for: selectedIndex) {
            (collectionView.item(at: old) as? EmojiItem)?.isCurrent = false
        }
        selectedIndex = index
        if let new = indexPath(for: index) {
            (collectionView.item(at: new) as? EmojiItem)?.isCurrent = true
            collectionView.scrollToItems(at: [new], scrollPosition: .nearestHorizontalEdge)
        }
        updateFooter()
    }

    /// The selected emoji, its English and Chinese names, and its custom keywords.
    private func updateFooter() {
        guard let emoji = selectedEmoji else {
            previewLabel.stringValue = ""
            nameLabel.stringValue = ""
            return
        }
        previewLabel.stringValue = emoji.displaySymbol
        let name = NSMutableAttributedString(
            string: emoji.displayName,
            attributes: [.foregroundColor: NSColor.labelColor]
        )
        if !emoji.nameZh.isEmpty {
            name.append(NSAttributedString(
                string: "  \(emoji.nameZh)",
                attributes: [.foregroundColor: NSColor.secondaryLabelColor]
            ))
        }
        if let keywords = userData.customKeywords[emoji.emoji], !keywords.isEmpty {
            name.append(NSAttributedString(
                string: "  · \(keywords.joined(separator: ", "))",
                attributes: [.foregroundColor: NSColor.tertiaryLabelColor]
            ))
        }
        nameLabel.attributedStringValue = name
    }

    private func updateHint() {
        if keywordEmoji != nil {
            hintLabel.stringValue = "Save ↵    Cancel esc"
        } else {
            hintLabel.stringValue = "Next,Prev Category ⇥,⇧⇥    Menu ⌘P    Actions ⌘K"
        }
    }

    private func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        // Becoming first responder selects the whole query; put the caret at the end instead.
        if let editor = searchField.currentEditor() {
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        }
    }

    // MARK: - Category

    @objc private func categoryChanged() {
        endKeywordEditing(save: false)
        let tag = categoryPopup.selectedItem?.tag ?? 0
        filter = EmojiFilter.allFilters.indices.contains(tag) ? EmojiFilter.allFilters[tag] : .all
        reload()
        focusSearchField()
    }

    /// Tab and ⇧Tab, as in the Clipboard & Snippets panel.
    private func cycleCategory(by delta: Int) {
        let filters = EmojiFilter.allFilters
        let next = ((filters.firstIndex(of: filter) ?? 0) + delta + filters.count) % filters.count
        filter = filters[next]
        categoryPopup.selectItem(withTag: next)
        reload()
    }

    // MARK: - Commands

    /// ⌘ shortcuts, from the panel. Returns whether one was handled.
    func handleShortcut(_ event: NSEvent) -> Bool {
        // While keywords are being edited, ⌘C, ⌘V and the like belong to the keyword field.
        guard keywordEmoji == nil else { return false }
        if KeyShortcut.character("p", .command).matches(event) {
            categoryPopup.performClick(nil)
            return true
        }
        guard let command = EmojiCommand.matching(event) else { return false }
        run(command)
        return true
    }

    private func isEnabled(_ command: EmojiCommand) -> Bool {
        let emoji = selectedEmoji
        switch command {
        case .paste, .copyUnicode, .togglePin, .editKeywords:
            return emoji != nil
        case .movePinUp:
            return emoji.map { userData.canMovePin($0.emoji, by: -1) } ?? false
        case .movePinDown:
            return emoji.map { userData.canMovePin($0.emoji, by: 1) } ?? false
        case .resetRanking:
            return emoji.map { usage.frecency[$0.emoji] != nil } ?? false
        case .copySection:
            return selectedSection != nil
        case .showActions:
            return true
        }
    }

    private func title(_ command: EmojiCommand) -> String {
        switch command {
        case .paste:             return "Paste to \(context.targetAppName ?? "Active App")"
        case .copyUnicode:       return "Copy Unicode"
        case .togglePin:
            let pinned = selectedEmoji.map { userData.isPinned($0.emoji) } ?? false
            return pinned ? "Unpin Emoji" : "Pin Emoji"
        case .movePinUp:         return "Move Pin Up"
        case .movePinDown:       return "Move Pin Down"
        case .editKeywords:      return "Edit Custom Keywords…"
        case .resetRanking:      return "Reset Ranking"
        case .copySection:       return "Copy All Emoji in \(selectedSection?.title ?? "Section")"
        case .showActions:       return "Show Actions"
        }
    }

    private func run(_ command: EmojiCommand) {
        guard isEnabled(command) else {
            NSSound.beep()
            return
        }
        let emoji = selectedEmoji
        switch command {
        case .paste:
            guard let emoji else { return }
            onDismiss?()
            feature.paste(emoji, context: context)
        case .copyUnicode:
            guard let emoji else { return }
            onDismiss?()
            feature.copy(Emoji.unicodeNotation(emoji.displaySymbol))
        case .togglePin:
            guard let emoji else { return }
            feature.userData.update { $0.togglePin(emoji.emoji) }
            reload(keepingSelection: true)
        case .movePinUp, .movePinDown:
            guard let emoji else { return }
            feature.userData.update { $0.movePin(emoji.emoji, by: command == .movePinUp ? -1 : 1) }
            reload(keepingSelection: true)
        case .editKeywords:
            beginKeywordEditing()
        case .resetRanking:
            guard let emoji else { return }
            feature.usage.update { $0.resetRanking(emoji.emoji) }
            reload(keepingSelection: true)
        case .copySection:
            guard let section = selectedSection else { return }
            onDismiss?()
            feature.copy(section.emojis.map(\.displaySymbol).joined())
        case .showActions:
            showActionsMenu()
        }
    }

    // MARK: - Menus

    /// ⌘K: every action for the selected emoji, with its shortcut.
    private func showActionsMenu() {
        let menu = NSMenu()
        menu.delegate = menuTracker
        menu.autoenablesItems = false
        if let emoji = selectedEmoji {
            let header = NSMenuItem(title: "\(emoji.displaySymbol)  \(emoji.displayName)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())
        }
        for (number, group) in EmojiCommand.menuGroups.enumerated() {
            if number > 0 {
                menu.addItem(.separator())
            }
            for command in group {
                let item = NSMenuItem(
                    title: title(command),
                    action: #selector(runMenuCommand(_:)),
                    keyEquivalent: command.shortcut?.menuKeyEquivalent ?? ""
                )
                item.keyEquivalentModifierMask = command.shortcut?.modifiers ?? []
                item.target = self
                item.tag = EmojiCommand.allCases.firstIndex(of: command) ?? 0
                item.isEnabled = isEnabled(command)
                menu.addItem(item)
            }
        }
        popUp(menu)
    }

    @objc private func runMenuCommand(_ sender: NSMenuItem) {
        let item = menuTracker.itemToRun(for: sender)
        let commands = EmojiCommand.allCases
        guard commands.indices.contains(item.tag) else { return }
        run(commands[item.tag])
    }

    /// Opens `menu` under the selected cell, or above the footer when the cell is out of sight.
    private func popUp(_ menu: NSMenu) {
        if let path = indexPath(for: selectedIndex),
           let frame = collectionView.layoutAttributesForItem(at: path)?.frame,
           collectionView.visibleRect.intersects(frame) {
            // The collection view is flipped, so maxY is the cell's bottom edge.
            menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: frame.maxY), in: collectionView)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 16, y: 48), in: view)
        }
    }

    // MARK: - Custom keywords

    /// ⌘E: the footer turns into a field listing the selected emoji's keywords, comma separated.
    private func beginKeywordEditing() {
        guard let emoji = selectedEmoji else { return }
        keywordEmoji = emoji
        keywordField.stringValue = (userData.customKeywords[emoji.emoji] ?? []).joined(separator: ", ")
        keywordField.placeholderString = "Keywords for \(emoji.displayName), separated by commas"
        keywordField.isHidden = false
        nameLabel.isHidden = true
        updateHint()
        view.window?.makeFirstResponder(keywordField)
    }

    /// Leaves keyword editing, saving the field when `save` is set. Does nothing when not editing.
    private func endKeywordEditing(save: Bool) {
        guard let emoji = keywordEmoji else { return }
        keywordEmoji = nil
        if save {
            let keywords = EmojiUserData.keywords(from: keywordField.stringValue)
            feature.userData.update { $0.setKeywords(keywords, for: emoji.emoji) }
        }
        keywordField.isHidden = true
        nameLabel.isHidden = false
        updateHint()
        focusSearchField()
        if save {
            // New keywords can change what the query matches.
            reload(keepingSelection: true)
        }
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as AnyObject?) === searchField else { return }
        // While an input method is composing, the field holds unconverted Zhuyin/Pinyin; wait for the commit.
        if let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView, editor.hasMarkedText() {
            return
        }
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === keywordField {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                endKeywordEditing(save: true)
            case #selector(NSResponder.cancelOperation(_:)):
                endKeywordEditing(save: false)
            default:
                return false
            }
            return true
        }
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            select(navigation.move(from: selectedIndex, .up))
        case #selector(NSResponder.moveDown(_:)):
            select(navigation.move(from: selectedIndex, .down))
        case #selector(NSResponder.moveLeft(_:)):
            select(navigation.move(from: selectedIndex, .left))
        case #selector(NSResponder.moveRight(_:)):
            select(navigation.move(from: selectedIndex, .right))
        case #selector(NSResponder.insertNewline(_:)):
            run(.paste)
        case #selector(NSResponder.insertTab(_:)):
            cycleCategory(by: 1)
        case #selector(NSResponder.insertBacktab(_:)):
            cycleCategory(by: -1)
        case #selector(NSResponder.cancelOperation(_:)):
            if searchField.stringValue.isEmpty {
                onDismiss?()
            } else {
                searchField.stringValue = ""
                reload()
            }
        default:
            return false
        }
        return true
    }

    // MARK: - NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int {
        sections.count
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emojis.count
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: EmojiItem.identifier, for: indexPath)
        guard let emojiItem = item as? EmojiItem else { return item }
        let emoji = sections[indexPath.section].emojis[indexPath.item]
        let index = sectionStarts[indexPath.section] + indexPath.item
        emojiItem.configure(symbol: emoji.displaySymbol, tooltip: emoji.displayName)
        emojiItem.isCurrent = index == selectedIndex
        emojiItem.onClick = { [weak self] in
            guard let self else { return }
            self.endKeywordEditing(save: false)
            self.select(index)
            self.run(.paste)
        }
        return emojiItem
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSView {
        let view = collectionView.makeSupplementaryView(
            ofKind: kind,
            withIdentifier: EmojiSectionHeaderView.identifier,
            for: indexPath
        )
        let section = sections[indexPath.section]
        (view as? EmojiSectionHeaderView)?.configure(title: section.title, count: section.emojis.count)
        return view
    }
}

/// Never takes keyboard focus, so typing always goes to the search field.
final class PassiveCollectionView: NSCollectionView {
    override var acceptsFirstResponder: Bool { false }
}
