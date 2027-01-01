import AppKit

@MainActor
final class PreferencesWindowController: NSWindowController {
    static let shared = PreferencesWindowController()

    private var preferences = Preferences()
    private var formView: SettingsFormView?

    private init() {
        let window = EscClosableWindow(
            contentRect: NSRect(x: 0, y: 0, width: UtilityWindowMetrics.defaultWidth, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: UtilityWindowMetrics.minWidth, height: 400)
        window.backgroundColor = .windowBackgroundColor
        window.onEscape = { [weak window] in window?.orderOut(nil) }
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(preferences: Preferences) {
        self.preferences = preferences
        if formView == nil {
            let form = SettingsFormView(preferences: preferences)
            form.onChange = { [weak self] in
                self?.preferencesDidChange()
            }
            formView = form
            window?.contentView = FormChrome.wrapInWindowBackground(form)
        } else {
            formView?.reloadFromPreferences()
        }
    }

    override func showWindow(_ sender: Any?) {
        formView?.reloadFromPreferences()
        if let window {
            WindowPlacement.center(window)
        }
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }

    private func preferencesDidChange() {
        preferences.appearance.apply()
        NotificationCenter.default.post(name: .preferencesDidChange, object: preferences)
    }
}

extension Notification.Name {
    static let preferencesDidChange = Notification.Name("justView.preferencesDidChange")
}
