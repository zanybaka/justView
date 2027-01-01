import AppKit
import os.log
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let openLog = Logger(subsystem: "com.zanybaka.justView", category: "open")

    private var windowController: MainWindowController?
    let preferences: Preferences
    lazy var session = SessionController(preferences: preferences)
    private var pendingOpenURLs: [URL]?
    private var receivedLaunchServicesOpen = false
    private(set) var softwareUpdater: SoftwareUpdating = NoopSoftwareUpdater()

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        preferences.appearance.apply()
        #if !JUSTVIEW_NO_SPARKLE
        if UpdateConfiguration.isConfigured {
            softwareUpdater = SparkleSoftwareUpdater(preferences: preferences)
            softwareUpdater.scheduleDeferredUpdateCheckIfNeeded()
        }
        #endif

        let launchURLs = pendingOpenURLs
        let initialFiles = launchURLs.map(orderedFiles) ?? []
        pendingOpenURLs = nil
        let controller = MainWindowController(session: session, preferences: preferences, initialFiles: initialFiles)
        controller.onOpenURLs = { [weak self] urls in
            _ = self?.handleOpen(urls: urls)
        }
        controller.chooseSource = { [weak self] kind in self?.chooseSource(kind) }
        controller.onMainWindowWillClose = { [weak self] in
            self?.terminateAll()
        }
        windowController = controller
        if initialFiles.isEmpty, let url = launchURLs?.first, AudioSource.canOpen(url) {
            controller.openAudio(url)
        }
        // Let the first decode or AVPlayer preparation overlap menu construction.
        // Install shortcuts synchronously before showing the window.
        setupMenus()
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        NotificationCenter.default.addObserver(
            forName: .preferencesDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.preferences.appearance.apply()
                self.softwareUpdater.preferencesDidChange()
                self.session.preferencesDidChange(self.preferences)
            }
        }

        if let pending = pendingOpenURLs {
            pendingOpenURLs = nil
            openFiles(pending)
        } else if !receivedLaunchServicesOpen {
            scheduleCommandLineOpenIfNeeded()
        }
        if let marker = getenv("JUSTVIEW_TTFP_MARKER"), strcmp(marker, "1") == 0 {
            diagnoseBenchmarkStall()
        }
    }

    /// The benchmark launches a fresh process and normally quits on the first frame.
    /// Report a missing open event separately from decoder or presentation failures.
    private func diagnoseBenchmarkStall() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            let state = self.windowController?.firstFrameDiagnostics ?? "no-window"
            fputs("justView.stalled pid=\(getpid()) open=\(self.receivedLaunchServicesOpen) \(state)\n", stderr)
            fflush(stderr)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { NSApp.terminate(nil) }
    }

    /// Terminal / benchmark harness: `justView.app/Contents/MacOS/justView /path/to.jpg`
    /// Deferred so Finder/`open -a` delegate path does not open twice.
    private func scheduleCommandLineOpenIfNeeded() {
        let urls = commandLineFileURLs()
        guard !urls.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.receivedLaunchServicesOpen else { return }
            _ = self.handleOpen(urls: urls)
        }
    }

    private func commandLineFileURLs() -> [URL] {
        CommandLine.arguments.dropFirst().compactMap { arg -> URL? in
            guard !arg.hasPrefix("-") else { return nil }
            let url = URL(fileURLWithPath: arg)
            return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
        }
    }

  // Legacy single-file open — must return true or macOS shows “cannot open … format”.
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        Self.openLog.info("openFile: \(filename, privacy: .private)")
        return handleOpen(urls: [URL(fileURLWithPath: filename)])
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        Self.openLog.info("openFiles: \(filenames.count) item(s)")
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        _ = handleOpen(urls: urls)
    }

    func application(_ sender: NSApplication, open files: [URL]) {
        Self.openLog.info("open urls: \(files.count) item(s)")
        _ = handleOpen(urls: files)
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @discardableResult
    private func handleOpen(urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        receivedLaunchServicesOpen = true
        if windowController == nil {
            pendingOpenURLs = urls
            return true
        }
        openFiles(urls)
        return true
    }

    private func orderedFiles(_ files: [URL]) -> [URL] {
        SupportedTypeRegistry.sanitizedOpenableURLs(files).sorted { a, b in
            preferences.nameSortOrder.compare(a.lastPathComponent, b.lastPathComponent) == .orderedAscending
        }
    }

    private func openFiles(_ files: [URL]) {
        let ordered = orderedFiles(files)
        guard let first = ordered.first else {
            if let url = files.first, AudioSource.canOpen(url) {
                windowController?.openAudio(url)
                windowController?.window?.makeKeyAndOrderFront(nil)
            }
            return
        }
        windowController?.leaveAudio()
        if windowController?.window?.isKeyWindow != true { windowController?.showWindow(nil) }
        session.open(url: first, preferences: preferences, batchURLs: ordered)
    }

    @objc private func resumeAudio() {
        let library = windowController?.audioView?.playback.library ?? AudioLibrary()
        if let url = library.history().first { openFiles([url]) }
        else { chooseSource(.file) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.audioView?.playback.checkpoint()
    }

    private func terminateAll() {
        for window in NSApp.windows {
            window.orderOut(nil)
        }
        NSApp.terminate(nil)
    }

    private func setupMenus() {
        let mainMenu = NSMenu()
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "justView"

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: appName)
        appMenuItem.submenu = appMenu

        appMenu.addItem(
            withTitle: "About \(appName)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(NSMenuItem.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        appMenu.addItem(prefs)

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu
        let openItem = NSMenuItem(title: "Open…", action: #selector(openDocument), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(openItem)
        let folderItem = NSMenuItem(title: "Open Audio Folder…", action: #selector(openAudioFolder), keyEquivalent: "o")
        folderItem.keyEquivalentModifierMask = [.command, .shift]
        folderItem.target = self
        fileMenu.addItem(folderItem)
        let playlistItem = NSMenuItem(title: "Open Playlist…", action: #selector(openPlaylist), keyEquivalent: "p")
        playlistItem.keyEquivalentModifierMask = [.command, .shift]
        playlistItem.target = self
        fileMenu.addItem(playlistItem)
        fileMenu.addItem(withTitle: "Resume Last Audio", action: #selector(resumeAudio), keyEquivalent: "").target = self
        let printItem = NSMenuItem(title: "Print…", action: #selector(printDocument(_:)), keyEquivalent: "p")
        printItem.target = self
        fileMenu.addItem(printItem)

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu
        let browsing = viewMenu.addItem(withTitle: "Browse Folder", action: nil, keyEquivalent: "")
        browsing.submenu = makeBrowsingMenu()
        viewMenu.addItem(.separator())
        addViewItem("Zoom In", action: #selector(ViewerView.zoomIn(_:)), key: "+", to: viewMenu)
        addViewItem("Zoom Out", action: #selector(ViewerView.zoomOut(_:)), key: "-", to: viewMenu)
        addViewItem("Actual Size", action: #selector(ViewerView.actualSize(_:)), key: "0", to: viewMenu)
        addViewItem("Zoom to Fit", action: #selector(ViewerView.zoomToFit(_:)), key: "9", to: viewMenu)
        viewMenu.addItem(NSMenuItem.separator())
        addViewItem(
            "Show Info",
            action: #selector(ViewerView.toggleInfoPanel(_:)),
            key: "i",
            modifiers: [],
            to: viewMenu
        )
        addViewItem("Enter Full Screen", action: #selector(ViewerView.enterFullScreen(_:)), key: "f", modifiers: [.command, .control], to: viewMenu)

        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu
        let shortcuts = NSMenuItem(title: "Keyboard Shortcuts", action: #selector(showShortcutsHelp), keyEquivalent: "")
        shortcuts.target = self
        helpMenu.addItem(shortcuts)

        #if !JUSTVIEW_NO_SPARKLE
        if UpdateConfiguration.isConfigured {
            let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
            updates.target = self
            appMenu.addItem(updates)
        }
        #endif
        appMenu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Quit \(appName)", action: #selector(quitApplication(_:)), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    func makeBrowsingMenu() -> NSMenu {
        let menu = NSMenu(title: "Browse Folder")
        for mode in FolderBrowsingMode.allCases {
            let item = menu.addItem(withTitle: mode.title, action: #selector(changeBrowsingMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
        }
        return menu
    }

    @objc private func changeBrowsingMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = FolderBrowsingMode(rawValue: raw) else { return }
        preferences.folderBrowsingMode = mode
    }

    @objc private func checkForUpdates() {
        softwareUpdater.checkForUpdates()
    }

    @objc private func openPreferences() {
        PreferencesWindowController.shared.bind(preferences: preferences)
        PreferencesWindowController.shared.showWindow(nil)
    }

    @objc private func printDocument(_ sender: Any?) {
        windowController?.printCurrentImage(sender)
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(changeBrowsingMode(_:)) {
            menuItem.state = menuItem.representedObject as? String == preferences.folderBrowsingMode.rawValue ? .on : .off
            return true
        }
        if menuItem.action == #selector(printDocument(_:)) {
            return session.printableImage() != nil
        }
        if menuItem.action == #selector(ViewerView.toggleInfoPanel(_:)) {
            return session.canShowInfoPanel()
        }
        return true
    }

    @objc private func openAudioFolder() { chooseSource(.folder) }
    @objc private func openPlaylist() { chooseSource(.playlist) }
    @objc private func openDocument(_ sender: Any?) { chooseSource(.file) }

    private func chooseSource(_ kind: AudioOpenKind) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder
        panel.allowsMultipleSelection = false
        if kind == .file { panel.allowedContentTypes = Array(SupportedTypeRegistry.supportedUTTypeSet) }
        if kind == .playlist { panel.allowedContentTypes = [UTType(filenameExtension: "m3u")].compactMap { $0 } }
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            DispatchQueue.main.async {
                _ = self?.handleOpen(urls: [url])
            }
        }
    }

    @objc private func quitApplication(_ sender: Any?) {
        terminateAll()
    }

    @objc private func showShortcutsHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Keyboard shortcuts"
        alert.informativeText = """
        ⌘← / ⌘→ — previous / next file · photos also accept ← / →
        Audio: ⇧⌘O — folder · ⇧⌘P — playlist · L — list · ↑ ↓ and Return — choose a track
        Audio: Space — play / pause · ← / → — seek 15 seconds · ⌘← / ⌘→ — skip
        Video: Space — play / pause · ← / → — seek 15 seconds
        ⌥⌘← / ⌥⌘→ — previous / next video, skipping photos
        Click or tap the video once — play / pause · twice — full screen
        ↑ / ↓ — volume · M — mute
        Tab — focus controls · arrows — navigate · Enter — activate · Esc — leave controls
        ⌫ — move current photo or video to Trash (no confirmation)
        ⌘O — open file · ⌘P — print
        ⌘ + / ⌘ − — zoom in / out
        ⌘0 — actual size · ⌘9 — zoom to fit
        i or ш — info panel · f or а — full screen (any layout)
        Esc — exit full screen · in a window, dismiss Info or controls before quitting
        ⌘, — settings · ⌃⌘F — full screen
        Scroll wheel — zoom (mouse) or pan (trackpad)
        """
        alert.runModal()
    }

    private func addViewItem(
        _ title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = .command,
        to menu: NSMenu
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = nil
        menu.addItem(item)
    }
}
