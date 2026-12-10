import AppKit

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    var onMainWindowWillClose: (() -> Void)?
    var onOpenURLs: (([URL]) -> Void)?
    private let session: SessionController
    private let preferences: Preferences
    private let viewerView: ViewerView
    private var sessionObservation: NSObjectProtocol?

    init(session: SessionController, preferences: Preferences) {
        self.session = session
        self.preferences = preferences
        self.viewerView = ViewerView(session: session)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.contentView = viewerView
        window.minSize = NSSize(width: 320, height: 240)
        window.collectionBehavior = [.fullScreenPrimary]
        super.init(window: window)
        viewerView.onOpenURLs = { [weak self] urls in
            self?.onOpenURLs?(urls)
        }
        window.delegate = self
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
            self?.syncTitle()
            if let url = self?.session.currentURL {
                InfoPanelController.shared.refreshIfVisible(for: url)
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
        super.showWindow(sender)
        maximizeToVisibleFrame()
        window?.makeKeyAndOrderFront(sender)
        window?.makeFirstResponder(viewerView)
    }

    /// Maximized to the screen work area (menu bar and Dock excluded); not macOS Full Screen.
    private func maximizeToVisibleFrame() {
        guard let window else { return }
        let screen = window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        window.setFrame(visible, display: true)
    }

    private func syncTitle() {
        guard let url = session.currentURL else {
            window?.representedURL = nil
            window?.title = Self.titleWithoutDocument
            return
        }
        window?.representedURL = url
        let name = url.lastPathComponent
        if let index = session.folderIndex, index.count > 1,
           let pos = index.urls.firstIndex(where: { $0.standardizedFileURL == url.standardizedFileURL }) {
            window?.title = "\(name) — \(pos + 1) of \(index.count)"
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
    }

    func windowDidResize(_ notification: Notification) {
        viewerView.windowDidResize()
    }

    func windowWillClose(_ notification: Notification) {
        onMainWindowWillClose?()
    }

    @objc func printCurrentImage(_ sender: Any?) {
        guard let decoded = session.printableImage() else {
            NSSound.beep()
            return
        }
        let title = session.currentURL?.lastPathComponent
        ImagePrinting.printImage(cgImage: decoded.cgImage, jobTitle: title)
    }
}