import AppKit

/// Never takes keyboard focus, so typing always goes to the search field.
final class PassiveTableView: NSTableView {
    override var acceptsFirstResponder: Bool { false }
}

/// Draws the keyboard selection as a rounded highlight; colors resolve at draw time, so
/// light/dark switches apply.
final class ListRowView: NSTableRowView {
    var isCurrent = false {
        didSet { if isCurrent != oldValue { needsDisplay = true } }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isCurrent else { return }
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 8, yRadius: 8).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

/// "Pinned", "Clipboard History  3 of 120" above each section.
final class ListHeaderView: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("ListHeaderView")
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .tertiaryLabelColor
        let stack = NSStackView(views: [titleLabel, countLabel])
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, count: String) {
        titleLabel.stringValue = title
        countLabel.stringValue = count
    }
}

/// One list row: icon, single-line title, and an accessory on the right (age or keyword).
final class ListCellView: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("ListCellView")
    static let iconSize: CGFloat = 22

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let accessoryLabel = TagLabel()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        accessoryLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        accessoryLabel.setContentHuggingPriority(.required, for: .horizontal)
        for view in [iconView, titleLabel, accessoryLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSize),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: accessoryLabel.leadingAnchor, constant: -8),
            accessoryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            accessoryLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ item: ListItem, icon: NSImage?) {
        iconView.image = icon
        titleLabel.stringValue = item.title.isEmpty ? " " : item.title
        accessoryLabel.configure(text: item.accessory ?? "", isTag: item.accessoryStyle == .tag)
    }
}

/// Plain secondary text, or a rounded tag around a snippet keyword.
final class TagLabel: NSTextField {
    private var isTag = false

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, isTag: Bool) {
        self.isTag = isTag
        stringValue = isTag && !text.isEmpty ? " \(text) " : text
        font = isTag ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 11)
        textColor = .secondaryLabelColor
        isHidden = text.isEmpty
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isTag {
            NSColor.labelColor.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        }
        super.draw(dirtyRect)
    }
}

/// The right-hand pane: a preview on top, labelled facts underneath.
final class DetailView: NSView {
    /// Long texts are shown up to here.
    private static let previewLimit = 20_000

    private let textScroll = NSScrollView()
    private let textView = NSTextView()
    private let imageView = NSImageView()
    private let swatch = SwatchView()
    private let swatchLabel = NSTextField(labelWithString: "")
    private let separator = PanelStyle.separator()
    private let metadataStack = NSStackView()
    private let placeholderLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .labelColor
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textScroll.documentView = textView
        textScroll.drawsBackground = false
        textScroll.hasVerticalScroller = true
        textScroll.autohidesScrollers = true

        imageView.imageScaling = .scaleProportionallyDown
        imageView.imageAlignment = .alignCenter
        swatchLabel.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        swatchLabel.alignment = .center

        placeholderLabel.font = .systemFont(ofSize: 13)
        placeholderLabel.textColor = .tertiaryLabelColor

        metadataStack.orientation = .vertical
        metadataStack.alignment = .leading
        metadataStack.spacing = 6
        // The metadata takes the height its rows need and the preview takes the rest. The previews
        // also give way to the panel's fixed size: a full-size image would otherwise widen the
        // window (compression resistance beats the window's stay-put priority).
        metadataStack.setHuggingPriority(.required, for: .vertical)
        for preview in [textScroll, imageView, swatch] as [NSView] {
            for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
                preview.setContentHuggingPriority(.init(1), for: orientation)
                preview.setContentCompressionResistancePriority(.init(1), for: orientation)
            }
        }

        for view in [textScroll, imageView, swatch, swatchLabel, metadataStack, placeholderLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        addSubview(separator)

        NSLayoutConstraint.activate([
            textScroll.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            textScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            textScroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -10),

            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            imageView.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -10),

            swatch.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            swatch.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            swatch.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            swatch.bottomAnchor.constraint(equalTo: swatchLabel.topAnchor, constant: -10),
            swatchLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            swatchLabel.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -14),

            placeholderLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholderLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            separator.bottomAnchor.constraint(equalTo: metadataStack.topAnchor, constant: -10),

            metadataStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            metadataStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            metadataStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        configure(nil, placeholder: "")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ content: DetailContent?, placeholder: String = "") {
        textScroll.isHidden = true
        imageView.isHidden = true
        swatch.isHidden = true
        swatchLabel.isHidden = true
        placeholderLabel.isHidden = content != nil
        separator.isHidden = content == nil
        placeholderLabel.stringValue = placeholder
        metadataStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let content else { return }

        switch content.preview {
        case .text(let text):
            textScroll.isHidden = false
            let shown = text.count > Self.previewLimit ? String(text.prefix(Self.previewLimit)) + "\n…" : text
            textView.string = shown
            textView.scroll(.zero)
        case .image(let image):
            imageView.isHidden = false
            imageView.image = image
        case .color(let color, let label):
            swatch.isHidden = false
            swatchLabel.isHidden = false
            swatch.color = color
            swatchLabel.stringValue = label
        }

        for (index, entry) in content.metadata.enumerated() {
            if index > 0 {
                let line = PanelStyle.separator()
                metadataStack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: metadataStack.widthAnchor).isActive = true
            }
            let label = NSTextField(labelWithString: entry.label)
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            let value = NSTextField(labelWithString: entry.value)
            value.font = .systemFont(ofSize: 12)
            value.alignment = .right
            value.lineBreakMode = .byTruncatingMiddle
            value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let row = NSStackView(views: [label, value])
            row.distribution = .fill
            row.setHuggingPriority(.required, for: .vertical)
            metadataStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: metadataStack.widthAnchor).isActive = true
        }
    }
}

/// A rounded color sample with a hairline border, so white and transparent colors show.
final class SwatchView: NSView {
    var color: NSColor = .clear {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        color.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}

@MainActor
enum ListIconRenderer {
    private static let appIcons = NSCache<NSString, NSImage>()

    static func image(for icon: ListIcon) -> NSImage? {
        switch icon {
        case .symbol(let name):
            return PanelStyle.symbol(name, size: 15, color: .secondaryLabelColor)
        case .image(let image):
            return image
        case .color(let color):
            let size = NSSize(width: ListCellView.iconSize, height: ListCellView.iconSize)
            return NSImage(size: size, flipped: false) { rect in
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 2.5, dy: 2.5), xRadius: 5, yRadius: 5)
                color.setFill()
                path.fill()
                NSColor.separatorColor.setStroke()
                path.stroke()
                return true
            }
        case .app(let bundleID):
            guard let bundleID else { return PanelStyle.symbol("doc.on.clipboard", size: 15, color: .secondaryLabelColor) }
            if let cached = appIcons.object(forKey: bundleID as NSString) { return cached }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return PanelStyle.symbol("doc.text", size: 15, color: .secondaryLabelColor)
            }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            appIcons.setObject(icon, forKey: bundleID as NSString)
            return icon
        case .file(let path):
            return NSWorkspace.shared.icon(forFile: path)
        }
    }
}
