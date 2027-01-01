import AppKit

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    var onMainWindowWillClose: (() -> Void)?
    var onOpenURLs: (([URL]) -> Void)?
    private let session: SessionController
    private let preferences: Preferences
    private let viewerView: ViewerView
    private var sessionObservation: NSObjectProtocol?

    init(session: SessionController, preferences: Preferences, initialFiles: [URL] = []) {
        self.session = session
        self.preferences = preferences
        self.viewerView = ViewerView(session: session)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let screen = NSScreen.main
        let content = screen.map { NSWindow.contentRect(forFrameRect: $0.visibleFrame, styleMask: style) }
            ?? NSRect(x: 0, y: 0, width: 960, height: 640)
        // Start decoding while AppKit creates the window. Use its final content
        // size from the outset so the first photo has the right Retina resolution.
        if let first = initialFiles.first {
            viewerView.setFrameSize(content.size)
            let scale = screen?.backingScaleFactor ?? 2
            session.viewportMaxDisplayPixels = { Int(max(content.width, content.height) * scale) }
            session.open(url: first, preferences: preferences, batchURLs: initialFiles)
        }
        let window = NSWindow(contentRect: content, styleMask: style, backing: .buffered, defer: true)
        window.contentView = viewerView
        window.minSize = NSSize(width: 320, height: 240)
        window.collectionBehavior = [.fullScreenPrimary]
        super.init(window: window)
        viewerView.onOpenURLs = { [weak self] urls in
            self?.onOpenURLs?(urls)
        }
        window.delegate = self
        session.onFolderIndexChanged = { [weak self] in
            self?.syncTitle()
            self?.viewerView.videoView?.refreshVideoNavigation()
        }
        session.viewportMaxDisplayPixels = { [weak self] in
            guard let self, let window = self.window else { return 4096 }
            let scale = ViewerGeometry.effectiveBackingScale(window: window)
            let size = (window.contentView ?? viewerView).bounds.size
            return Int(max(size.width, size.height) * scale)
        }
        sessionObservation = NotificationCenter.default.addObserver(
            forName: .sessionDidChangeCurrentURL,
            object: session,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncTitle()
                InfoPanelController.existing?.refreshIfVisible(for: self?.session.currentURL)
            }
        }
        syncTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let sessionObservation {
            NotificationCenter.default.removeObserver(sessionObservation)
        }
    }

    override func showWindow(_ sender: Any?) {
        maximizeToVisibleFrame()
        super.showWindow(sender)
        window?.makeFirstResponder(viewerView)
    }

    /// Maximized to the screen work area (menu bar and Dock excluded); not macOS Full Screen.
    private func maximizeToVisibleFrame() {
        guard let window else { return }
        let screen = window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame, window.frame != visible else { return }
        window.setFrame(visible, display: window.isVisible)
    }

    private func syncTitle() {
        guard let url = session.currentURL else {
            window?.representedURL = nil
            window?.title = Self.titleWithoutDocument
            return
        }
        window?.representedURL = url
        let name = url.lastPathComponent
        if let index = session.folderIndex, index.count > 1, !index.currentIsException {
            window?.title = "\(name) — \(index.currentIndex + 1) of \(index.count)"
        } else {
            window?.title = name
        }
    }

    /// Shown when no image is open (e.g. after launch).
    private static var titleWithoutDocument: String {
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "justView"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(appName) \(version) (\(build))"
    }

    func windowDidBecomeKey(_ notification: Notification) {
        window?.makeFirstResponder(viewerView)
        viewerView.videoView?.showControls()
    }

    func windowDidResignKey(_ notification: Notification) {
        viewerView.videoView?.restoreCursor()
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        viewerView.videoView?.showControls()
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        viewerView.videoView?.showControls()
    }

    func windowDidResize(_ notification: Notification) {
        viewerView.windowDidResize()
    }

    func windowWillClose(_ notification: Notification) {
        viewerView.stopVideo()
        onMainWindowWillClose?()
    }

    @objc func printCurrentImage(_ sender: Any?) {
        guard let decoded = session.printableImage() else {
            NSSound.beep()
            return
        }
        let title = session.currentURL?.lastPathComponent
        ImagePrinting.printImage(content: decoded.content, jobTitle: title)
    }
}
