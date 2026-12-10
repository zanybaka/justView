import AppKit

@MainActor
final class InfoPanelController: NSWindowController, NSWindowDelegate {
    static let shared = InfoPanelController()

    private let contentView = InfoPanelContentView()
    private var lastFrameOrigin: CGPoint?
    private var currentURL: URL?

    var isVisible: Bool { window?.isVisible == true }

    private init() {
        let window = EscClosableWindow(
            contentRect: NSRect(x: 0, y: 0, width: UtilityWindowMetrics.defaultWidth, height: 440),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Info"
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: UtilityWindowMetrics.minWidth, height: 320)
        window.backgroundColor = .windowBackgroundColor
        window.hidesOnDeactivate = false
        super.init(window: window)
        window.onEscape = { [weak self] in self?.closePanel() }
        window.contentView = FormChrome.wrapInWindowBackground(contentView)
        window.delegate = self

        contentView.onShowInFinder = { [weak self] in
            guard let url = self?.currentURL else { return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        contentView.onCopyPath = { [weak self] in
            guard let url = self?.currentURL else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func closePanel() {
        window?.orderOut(nil)
    }

    func toggle(for url: URL?) {
        guard let url else { return }
        if window?.isVisible == true {
            window?.orderOut(nil)
            return
        }
        present(url: url)
    }

    func refreshIfVisible(for url: URL?) {
        guard window?.isVisible == true, let url else { return }
        present(url: url)
    }

    private func present(url: URL) {
        currentURL = url
        let snapshot = ImageInfoLoader.load(url: url)
        contentView.apply(snapshot: snapshot)
        window?.representedURL = url
        window?.title = "Info"
        showWindow(nil)
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if let origin = lastFrameOrigin {
            var frame = window.frame
            frame.origin = origin
            window.setFrame(frame, display: true)
        } else {
            let screen = (NSApp.keyWindow ?? NSApp.mainWindow)?.screen ?? NSScreen.main
            WindowPlacement.center(window, on: screen)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let window {
            lastFrameOrigin = window.frame.origin
        }
    }
}