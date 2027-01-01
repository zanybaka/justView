import AppKit
import UniformTypeIdentifiers

@MainActor
final class SettingsFormView: NSView {
    override var isFlipped: Bool { true }

    var onChange: (() -> Void)?

    private let preferences: Preferences
    private let appearancePopUp = NSPopUpButton()
    private let preloadPopUp = NSPopUpButton()
    private let sortPopUp = NSPopUpButton()
    private let browsingPopUp = NSPopUpButton()
    private let endModePopUp = NSPopUpButton()
    private let sparkleSwitch = NSButton()
    private let defaultViewerButton = NSButton()

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init(frame: .zero)
        configureControls()
        buildForm()
        reloadFromPreferences()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshBrowsingMode),
                                               name: .folderBrowsingModeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshEndMode),
                                               name: .videoEndModeChanged, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reloadFromPreferences() {
        refreshBrowsingMode()
        refreshEndMode()
        appearancePopUp.selectItem(at: AppearancePreference.allCases.firstIndex(of: preferences.appearance) ?? 0)
        preloadPopUp.selectItem(at: PreloadingMode.allCases.firstIndex(of: preferences.preloadingMode) ?? 0)
        sortPopUp.selectItem(at: preferences.nameSortOrder == .finder ? 0 : 1)
        sparkleSwitch.state = preferences.sparkleAutoCheck ? .on : .off
    }

    @objc private func refreshBrowsingMode() {
        browsingPopUp.selectItem(withTitle: preferences.folderBrowsingMode.title)
    }

    @objc private func changeBrowsingMode() {
        let index = browsingPopUp.indexOfSelectedItem
        guard FolderBrowsingMode.allCases.indices.contains(index) else { return }
        preferences.folderBrowsingMode = FolderBrowsingMode.allCases[index]
    }

    @objc private func refreshEndMode() {
        endModePopUp.selectItem(withTitle: preferences.videoEndMode.title)
    }

    @objc private func changeEndMode() {
        let index = endModePopUp.indexOfSelectedItem
        guard VideoEndMode.allCases.indices.contains(index) else { return }
        preferences.videoEndMode = VideoEndMode.allCases[index]
    }

    private func configureControls() {
        for mode in AppearancePreference.allCases {
            appearancePopUp.addItem(withTitle: mode.settingsTitle)
        }
        for mode in PreloadingMode.allCases {
            preloadPopUp.addItem(withTitle: mode.settingsTitle)
        }
        sortPopUp.addItem(withTitle: NameSortOrder.finder.settingsTitle)
        sortPopUp.addItem(withTitle: NameSortOrder.strict.settingsTitle)

        browsingPopUp.addItems(withTitles: FolderBrowsingMode.allCases.map(\.title))
        browsingPopUp.target = self
        browsingPopUp.action = #selector(changeBrowsingMode)
        browsingPopUp.setAccessibilityLabel("Browse folder")
        endModePopUp.addItems(withTitles: VideoEndMode.allCases.map(\.title))
        endModePopUp.target = self
        endModePopUp.action = #selector(changeEndMode)
        endModePopUp.setAccessibilityLabel("When a video ends")
        [appearancePopUp, preloadPopUp, sortPopUp, browsingPopUp, endModePopUp].forEach { popup in
            popup.controlSize = .regular
            popup.translatesAutoresizingMaskIntoConstraints = false
            popup.widthAnchor.constraint(equalToConstant: FormChrome.controlColumnWidth).isActive = true
        }

        appearancePopUp.target = self
        appearancePopUp.action = #selector(valueChanged)
        preloadPopUp.target = self
        preloadPopUp.action = #selector(valueChanged)
        sortPopUp.target = self
        sortPopUp.action = #selector(valueChanged)

        FormChrome.prepareSwitchButton(sparkleSwitch)
        sparkleSwitch.target = self
        sparkleSwitch.action = #selector(valueChanged)

        defaultViewerButton.title = "Set as Default Viewer…"
        defaultViewerButton.bezelStyle = .rounded
        defaultViewerButton.controlSize = .regular
        defaultViewerButton.target = self
        defaultViewerButton.action = #selector(makeDefaultViewer)
        defaultViewerButton.translatesAutoresizingMaskIntoConstraints = false
        defaultViewerButton.widthAnchor.constraint(equalToConstant: FormChrome.controlColumnWidth).isActive = true
    }

    private func buildForm() {
        let sectionStack = FormChrome.makeSectionForm(in: self, scrollable: true)

        addSection(to: sectionStack, title: "Appearance") {
            $0.addRow(
                title: "Theme",
                detail: "Choose how justView matches light, dark, or system appearance.",
                control: appearancePopUp
            )
        }

        addSection(to: sectionStack, title: "Viewing") {
            $0.addRow(
                title: "Browse folder",
                detail: "Automatic follows the first file you open. Photos stay with photos and videos with videos.",
                control: browsingPopUp
            )
            $0.addSeparator()
            $0.addRow(
                title: "Prefetch neighboring photos",
                detail: "Preload nearby images in the folder. Faster navigation uses more memory.",
                control: preloadPopUp
            )
            $0.addSeparator()
            $0.addRow(
                title: "Sort order in folder",
                detail: "Order used when moving between files with the arrow keys.",
                control: sortPopUp
            )
            $0.addSeparator()
            $0.addRow(
                title: "When a video ends",
                detail: "Play Next Video skips photos and stops after the last video in the folder.",
                control: endModePopUp
            )
        }

        #if !JUSTVIEW_NO_SPARKLE
        if UpdateConfiguration.isConfigured {
            addSection(to: sectionStack, title: "Updates") {
                $0.addRow(
                    title: "Check for updates automatically",
                    detail: "Look for new justView releases in the background.",
                    control: sparkleSwitch,
                    controlColumnWidth: FormChrome.valueColumnMinWidth
                )
            }
        }
        #endif

        addSection(to: sectionStack, title: "Default App") {
            $0.addRow(
                title: "Open images with justView",
                detail: "Registers common still-image formats. macOS may ask you to confirm each type.",
                control: defaultViewerButton
            )
        }
    }

    private func addSection(to sectionStack: FlippedFormStackView, title: String, configure: (SettingsGroupView) -> Void) {
        let header = FormChrome.makeSectionHeader(title)
        let headerWrap = NSView()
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

        let group = SettingsGroupView()
        configure(group)
        sectionStack.addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: sectionStack.widthAnchor).isActive = true
        sectionStack.setCustomSpacing(FormChrome.sectionTop, after: group)
    }

    @objc private func valueChanged() {
        let aIdx = appearancePopUp.indexOfSelectedItem
        if aIdx >= 0, aIdx < AppearancePreference.allCases.count {
            preferences.appearance = AppearancePreference.allCases[aIdx]
        }
        let pIdx = preloadPopUp.indexOfSelectedItem
        if pIdx >= 0, pIdx < PreloadingMode.allCases.count {
            preferences.preloadingMode = PreloadingMode.allCases[pIdx]
        }
        preferences.nameSortOrder = sortPopUp.indexOfSelectedItem == 0 ? .finder : .strict
        preferences.sparkleAutoCheck = sparkleSwitch.state == .on
        onChange?()
    }

    @objc private func makeDefaultViewer() {
        let appURL = Bundle.main.bundleURL
        for utiString in SupportedTypeRegistry.defaultViewerUTIs {
            guard let uti = UTType(utiString) else { continue }
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: uti) { _ in }
        }
        let alert = NSAlert()
        alert.messageText = "Default viewer"
        alert.informativeText =
            "macOS may show confirmation for JPEG, PNG, and HEIC. For other formats, use Finder → Get Info → Open with."
        alert.runModal()
    }
}

// MARK: - Group panel

@MainActor
private final class SettingsGroupView: FormGroupPanel {
    func addRow(title: String, detail: String, control: NSView, controlColumnWidth: CGFloat = FormChrome.controlColumnWidth) {
        FormChrome.addLabeledControlRow(
            to: self,
            title: title,
            detail: detail,
            control: control,
            controlColumnWidth: controlColumnWidth
        )
    }
}
