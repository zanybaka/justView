import AppKit

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    var onMainWindowWillClose: (() -> Void)?
    var onOpenURLs: (([URL]) -> Void)?
    var chooseSource: ((AudioOpenKind) -> Void)?
    private(set) var audioView: AudioView?
    private var savedFrame: NSRect?
    private let session: SessionController
    private let preferences: Preferences
    private let viewerView: ViewerView
    private var sessionObservation: NSObjectProtocol?

    var firstFrameDiagnostics: String {
        if audioView != nil { return "route=audio" }
        let route = session.currentURL == nil ? "empty" : (session.isVideo ? "video" : "image")
        let detail = viewerView.videoView?.firstFrameDiagnostics ?? "no-player"
        return "route=\(route) error=\(session.errorMessage != nil) \(detail)"
    }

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
        if audioView == nil { maximizeToVisibleFrame() }
        super.showWindow(sender)
        window?.makeFirstResponder(audioView ?? (viewerView as NSView))
    }

    /// Maximized to the screen work area (menu bar and Dock excluded); not macOS Full Screen.
    private func maximizeToVisibleFrame() {
        guard let window else { return }
        let screen = window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame, window.frame != visible else { return }
        window.setFrame(visible, display: window.isVisible)
    }

    func openAudio(_ url: URL) {
        guard let window else { return }
        if audioView == nil {
            session.leaveForAudio()
            let audio = AudioView()
            audio.onOpenURLs = onOpenURLs
            audio.chooseSource = chooseSource
            audioView = audio
            window.contentView = audio
            window.minSize = NSSize(width: 825, height: 550)
            if !window.styleMask.contains(.fullScreen), let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                savedFrame = window.frame
                let size = NSSize(width: min(1120, visible.width), height: min(700, visible.height))
                window.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                                       width: size.width, height: size.height), display: false)
            }
        }
        audioView?.open(url)
        window.makeFirstResponder(audioView)
    }

    func leaveAudio() {
        guard let audioView, let window else { return }
        audioView.close()
        self.audioView = nil
        window.contentView = viewerView
        window.minSize = NSSize(width: 320, height: 240)
        if let savedFrame, !window.styleMask.contains(.fullScreen) {
            window.setFrame(savedFrame, display: false)
        }
        savedFrame = nil
        window.makeFirstResponder(viewerView)
    }

    private func syncTitle() {
        guard audioView == nil else { return }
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
        window?.makeFirstResponder(audioView ?? (viewerView as NSView))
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
        if audioView == nil { viewerView.windowDidResize() }
    }

    func windowWillClose(_ notification: Notification) {
        audioView?.close()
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
