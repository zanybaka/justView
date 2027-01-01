import AppKit

@MainActor
final class InfoPanelContentView: NSView {
    override var isFlipped: Bool { true }

    var onShowInFinder: (() -> Void)?
    var onCopyPath: (() -> Void)?

    private let headerIcon = NSImageView()
    private let headerTitle = NSTextField(labelWithString: "")
    private let headerSubtitle = NSTextField(labelWithString: "")
    private let sectionStack = FlippedFormStackView()
    private let scroll = NSScrollView()
    private let document = FlippedView()
    private let headerRow = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildChrome()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        syncScrollDocumentSize()
    }

    func apply(snapshot: ImageInfoSnapshot) {
        headerTitle.stringValue = snapshot.fileName
        headerSubtitle.stringValue = snapshot.formatTitle
        headerIcon.image = NSWorkspace.shared.icon(forFile: snapshot.fileURL.path)

        sectionStack.arrangedSubviews.forEach { view in
            sectionStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        addSection(title: "General") { group in
            if let byteSize = snapshot.byteSize {
                group.addRow(label: "Size", value: ImageInfoLoader.formatByteCount(byteSize))
            }
            if let duration = snapshot.duration {
                group.addRow(label: "Duration", value: duration, monospacedDigits: true)
            }
            if let dimensions = snapshot.dimensionLine {
                group.addRow(label: "Dimensions", value: dimensions, monospacedDigits: true)
                let mp = megapixels(width: snapshot.pixelWidth, height: snapshot.pixelHeight)
                if snapshot.duration == nil, let mp {
                    group.addRow(label: "Resolution", value: mp)
                }
            }
            if let orientation = snapshot.orientationTitle {
                group.addRow(label: "Orientation", value: orientation)
            }
        }

        if snapshot.hasCaptureDetails {
            addSection(title: "Capture") { group in
                if let captured = snapshot.capturedAt {
                    group.addRow(label: "Date", value: formatCaptureDate(captured))
                }
                if let camera = snapshot.cameraLine {
                    group.addRow(label: "Camera", value: camera)
                }
                if let exposure = snapshot.exposureLine {
                    group.addRow(label: "Exposure", value: exposure, monospacedDigits: true)
                }
            }
        }

        addSection(title: "File") { group in
            group.addRow(label: "Kind", value: snapshot.formatTitle)
            group.addSeparator()
            group.addActionRow(
                title: "Show in Finder",
                detail: "Reveal this file in a Finder window.",
                buttonTitle: "Reveal"
            ) { [weak self] in
                self?.onShowInFinder?()
            }
            group.addSeparator()
            group.addActionRow(
                title: "Copy path",
                detail: "Paste the full path into another app.",
                buttonTitle: "Copy"
            ) { [weak self] in
                self?.onCopyPath?()
            }
        }
        needsLayout = true
    }

    private func buildChrome() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true

        sectionStack.orientation = .vertical
        sectionStack.alignment = .width
        sectionStack.spacing = 0
        sectionStack.translatesAutoresizingMaskIntoConstraints = false

        configureHeader()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(headerRow)
        document.addSubview(sectionStack)

        let margin = FormChrome.formMargin
        NSLayoutConstraint.activate([
            headerRow.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: margin),
            headerRow.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -margin),
            headerRow.topAnchor.constraint(equalTo: document.topAnchor, constant: margin),
            sectionStack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: margin),
            sectionStack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -margin),
            sectionStack.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: FormChrome.sectionTop),
            sectionStack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -margin),
        ])

        scroll.documentView = document
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func configureHeader() {
        headerIcon.translatesAutoresizingMaskIntoConstraints = false
        headerIcon.imageScaling = .scaleProportionallyDown
        NSLayoutConstraint.activate([
            headerIcon.widthAnchor.constraint(equalToConstant: 48),
            headerIcon.heightAnchor.constraint(equalToConstant: 48),
        ])

        headerTitle.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        headerTitle.lineBreakMode = .byTruncatingMiddle
        headerTitle.maximumNumberOfLines = 2
        headerTitle.isSelectable = false

        headerSubtitle.font = NSFont.systemFont(ofSize: 12)
        headerSubtitle.textColor = .secondaryLabelColor
        headerSubtitle.lineBreakMode = .byTruncatingTail
        headerSubtitle.isSelectable = false

        let textStack = NSStackView(views: [headerTitle, headerSubtitle])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 14
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        headerRow.addArrangedSubview(headerIcon)
        headerRow.addArrangedSubview(textStack)
    }

    private func syncScrollDocumentSize() {
        let width = scroll.contentView.bounds.width
        guard width > 1 else { return }
        document.layoutSubtreeIfNeeded()
        let contentBottom = max(headerRow.frame.maxY, sectionStack.frame.maxY) + FormChrome.formMargin
        let height = max(contentBottom, scroll.bounds.height)
        let size = NSSize(width: width, height: height)
        if document.frame.size != size {
            document.setFrameSize(size)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func addSection(title: String, configure: (InfoGroupView) -> Void) {
        let header = FormChrome.makeSectionHeader(title)
        let headerWrap = FlippedView()
        headerWrap.translatesAutoresizingMaskIntoConstraints = false
        header.translatesAutoresizingMaskIntoConstraints = false
        headerWrap.addSubview(header)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: headerWrap.leadingAnchor),
            header.trailingAnchor.constraint(lessThanOrEqualTo: headerWrap.trailingAnchor),
            header.topAnchor.constraint(equalTo: headerWrap.topAnchor),
            header.bottomAnchor.constraint(equalTo: headerWrap.bottomAnchor),
        ])
        sectionStack.addArrangedSubview(headerWrap)
        headerWrap.widthAnchor.constraint(equalTo: sectionStack.widthAnchor).isActive = true
        sectionStack.setCustomSpacing(FormChrome.sectionHeaderBottom, after: headerWrap)

        let group = InfoGroupView()
        configure(group)
        sectionStack.addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: sectionStack.widthAnchor).isActive = true
        sectionStack.setCustomSpacing(FormChrome.sectionTop, after: group)
    }

    private func megapixels(width: Int?, height: Int?) -> String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        let mp = Double(width * height) / 1_000_000
        if mp >= 10 {
            return String(format: "%.1f megapixels", mp)
        }
        return String(format: "%.2f megapixels", mp)
    }

    private func formatCaptureDate(_ raw: String) -> String {
        let parsers = ["yyyy:MM:dd HH:mm:ss", "yyyy-MM-dd HH:mm:ss"]
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .short
        for pattern in parsers {
            let inFmt = DateFormatter()
            inFmt.locale = Locale(identifier: "en_US_POSIX")
            inFmt.dateFormat = pattern
            if let date = inFmt.date(from: raw) {
                return out.string(from: date)
            }
        }
        return raw
    }
}

// MARK: - Group panel

@MainActor
private final class InfoGroupView: FormGroupPanel {
    private var actionHandlers: [Int: () -> Void] = [:]
    private var nextHandlerID = 0

    func addRow(label: String, value: String, monospacedDigits: Bool = false) {
        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 13)
        labelField.textColor = .secondaryLabelColor
        labelField.isSelectable = false

        let valueField = NSTextField(labelWithString: value)
        valueField.font = monospacedDigits
            ? NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            : NSFont.systemFont(ofSize: 13)
        valueField.alignment = .right
        valueField.lineBreakMode = .byTruncatingTail
        valueField.maximumNumberOfLines = 3
        valueField.isSelectable = false

        layoutKeyValueRow(labelField: labelField, valueField: valueField)
    }

    func addActionRow(title: String, detail: String, buttonTitle: String, handler: @escaping () -> Void) {
        let handlerID = nextHandlerID
        nextHandlerID += 1
        actionHandlers[handlerID] = handler

        let button = FormActionButton(title: buttonTitle, target: self, action: #selector(actionButtonTapped(_:)))
        button.tag = handlerID
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true

        FormChrome.addLabeledControlRow(
            to: self,
            title: title,
            detail: detail,
            control: button,
            controlColumnWidth: FormChrome.valueColumnMinWidth
        )
    }

    @objc private func actionButtonTapped(_ sender: NSButton) {
        actionHandlers[sender.tag]?()
    }

    private func layoutKeyValueRow(labelField: NSTextField, valueField: NSTextField) {
        let row = FlippedView()
        row.translatesAutoresizingMaskIntoConstraints = false
        labelField.translatesAutoresizingMaskIntoConstraints = false
        valueField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labelField)
        row.addSubview(valueField)
        NSLayoutConstraint.activate([
            labelField.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: FormChrome.rowPaddingH),
            labelField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            valueField.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -FormChrome.rowPaddingH),
            valueField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labelField.trailingAnchor.constraint(lessThanOrEqualTo: valueField.leadingAnchor, constant: -12),
            valueField.widthAnchor.constraint(greaterThanOrEqualToConstant: FormChrome.valueColumnMinWidth),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: FormChrome.rowPaddingV * 2 + 18),
        ])
        appendFullWidthRow(row)
    }
}