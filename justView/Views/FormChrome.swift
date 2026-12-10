import AppKit

/// Shared typography and section chrome aligned with macOS Settings-style forms.
enum FormChrome {
    static let horizontalInset: CGFloat = 20
    static let sectionTop: CGFloat = 20
    static let sectionHeaderBottom: CGFloat = 6
    static let groupCorner: CGFloat = 10
    static let rowPaddingV: CGFloat = 10
    static let rowPaddingH: CGFloat = 14
    static let controlColumnWidth: CGFloat = 200
    static let labelControlGap: CGFloat = 12
    static let valueColumnMinWidth: CGFloat = 140

    /// Window content root (no NSVisualEffectView — it breaks mouse hit-testing on controls).
    @MainActor
    static func wrapInWindowBackground(_ content: NSView) -> NSView {
        content
    }

    /// Side margins for utility forms (one inset layer — avoids double 40pt gutter in scroll views).
    static let formMargin: CGFloat = horizontalInset

    @MainActor
    static func makeSectionForm(in host: NSView, scrollable: Bool) -> FlippedFormStackView {
        let sectionStack = FlippedFormStackView()
        sectionStack.orientation = .vertical
        sectionStack.spacing = 0
        sectionStack.alignment = .width
        sectionStack.translatesAutoresizingMaskIntoConstraints = false
        sectionStack.setContentHuggingPriority(.required, for: .vertical)

        let margin = formMargin

        if scrollable {
            let scroll = NSScrollView()
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.hasVerticalScroller = true
            scroll.hasHorizontalScroller = false
            scroll.drawsBackground = false
            scroll.borderType = .noBorder
            scroll.autohidesScrollers = true

            let document = FlippedView()
            document.translatesAutoresizingMaskIntoConstraints = false
            document.addSubview(sectionStack)
            NSLayoutConstraint.activate([
                sectionStack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: margin),
                sectionStack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -margin),
                sectionStack.topAnchor.constraint(equalTo: document.topAnchor, constant: margin),
                sectionStack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -margin),
            ])

            scroll.documentView = document
            host.addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: host.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: host.bottomAnchor),
                document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            ])
            return sectionStack
        }

        host.addSubview(sectionStack)
        NSLayoutConstraint.activate([
            sectionStack.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: margin),
            sectionStack.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -margin),
            sectionStack.topAnchor.constraint(equalTo: host.topAnchor, constant: margin),
            sectionStack.bottomAnchor.constraint(lessThanOrEqualTo: host.bottomAnchor, constant: -margin),
        ])
        return sectionStack
    }

    @MainActor
    static func trailingControlColumn(_ control: NSView, width: CGFloat = controlColumnWidth) -> NSView {
        let wrap = NSView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(control)
        NSLayoutConstraint.activate([
            control.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
            control.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
            control.leadingAnchor.constraint(greaterThanOrEqualTo: wrap.leadingAnchor),
            wrap.widthAnchor.constraint(equalToConstant: width),
        ])
        return wrap
    }

    @MainActor
    static func prepareSwitchButton(_ button: NSButton) {
        button.setButtonType(.switch)
        button.title = ""
        button.attributedTitle = NSAttributedString(string: "")
        button.allowsMixedState = false
        button.imagePosition = .noImage
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @MainActor
    static func addLabeledControlRow(
        to panel: FormGroupPanel,
        title: String,
        detail: String,
        control: NSView,
        controlColumnWidth: CGFloat = FormChrome.controlColumnWidth
    ) {
        let titleField = NSTextField(labelWithString: title)
        titleField.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleField.lineBreakMode = .byWordWrapping
        titleField.maximumNumberOfLines = 0
        titleField.isSelectable = false

        let detailField = NSTextField(wrappingLabelWithString: detail)
        detailField.font = NSFont.systemFont(ofSize: 11)
        detailField.textColor = .secondaryLabelColor
        detailField.lineBreakMode = .byWordWrapping
        detailField.maximumNumberOfLines = 0
        detailField.isSelectable = false

        let labels = NSStackView(views: [titleField, detailField])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2
        labels.translatesAutoresizingMaskIntoConstraints = false
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)
        labels.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let controlWrap = trailingControlColumn(control, width: controlColumnWidth)
        let row = FlippedView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labels)
        row.addSubview(controlWrap)
        NSLayoutConstraint.activate([
            labels.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: rowPaddingH),
            labels.topAnchor.constraint(equalTo: row.topAnchor, constant: rowPaddingV),
            labels.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -rowPaddingV),
            controlWrap.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -rowPaddingH),
            controlWrap.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: rowPaddingV),
            controlWrap.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -rowPaddingV),
            controlWrap.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labels.trailingAnchor.constraint(equalTo: controlWrap.leadingAnchor, constant: -labelControlGap),
        ])
        panel.appendFullWidthRow(row)
    }

    @MainActor
    static func makeSectionHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title.uppercased())
        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.alignment = .natural
        label.lineBreakMode = .byTruncatingTail
        label.isSelectable = false
        return label
    }
}

final class FormActionButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FlippedFormStackView: NSStackView {
    override var isFlipped: Bool { true }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
class FormGroupPanel: NSView {
    override var isFlipped: Bool { true }
    private let stack = FlippedFormStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var stackView: FlippedFormStackView { stack }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: FormChrome.groupCorner,
            yRadius: FormChrome.groupCorner
        )
        NSColor.controlBackgroundColor.setFill()
        path.fill()
    }

    func appendFullWidthRow(_ row: NSView) {
        row.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    func addSeparator() {
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        let wrap = FlippedView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(sep)
        NSLayoutConstraint.activate([
            sep.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: FormChrome.rowPaddingH),
            sep.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -FormChrome.rowPaddingH),
            sep.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
            wrap.heightAnchor.constraint(equalToConstant: 1),
        ])
        appendFullWidthRow(wrap)
    }
}