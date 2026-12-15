import AppKit

/// One grid cell: the emoji centred in a rounded highlight that marks the keyboard selection.
final class EmojiItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("EmojiItem")

    private let label = NSTextField(labelWithString: "")
    private var cellView: EmojiCellView { view as! EmojiCellView }

    var onClick: (() -> Void)? {
        get { cellView.onClick }
        set { cellView.onClick = newValue }
    }

    var isCurrent = false {
        didSet { cellView.isCurrent = isCurrent }
    }

    override func loadView() {
        let cell = EmojiCellView()
        label.font = .systemFont(ofSize: 40)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        view = cell
    }

    func configure(symbol: String, tooltip: String) {
        label.stringValue = symbol
        view.toolTip = tooltip
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isCurrent = false
        onClick = nil
    }
}

/// Draws the selection highlight with dynamic colors (resolved in `updateLayer`, so light/dark
/// switches apply) and reports clicks without ever taking keyboard focus from the search field.
final class EmojiCellView: NSView {
    var onClick: (() -> Void)?

    var isCurrent = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = isCurrent
            ? NSColor.labelColor.withAlphaComponent(0.12).cgColor
            : NSColor.clear.cgColor
    }

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Handled here so NSCollectionView's own click-selection never runs.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?()
    }
}

/// "Smileys & People  560" above each section.
final class EmojiSectionHeaderView: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("EmojiSectionHeaderView")

    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = .tertiaryLabelColor
        let stack = NSStackView(views: [titleLabel, countLabel])
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, count: Int) {
        titleLabel.stringValue = title
        countLabel.stringValue = String(count)
    }
}
