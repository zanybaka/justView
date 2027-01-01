import AppKit

/// The viewer stays first responder so ordinary arrows still seek
/// until Tab explicitly enters the transport controls.
@MainActor
final class VideoControlBar: NSView {
    enum Target: Int, CaseIterable {
        case volume, speed, previousVideo, back, playback, forward, nextVideo, output, fullscreen, endMode, timeline
    }

    private(set) var focused: Target?
    private(set) var hovered: Target?
    private var views: [Target: NSView] = [:]
    private var volumeTray: NSStackView?
    private var volumeTracking = false
    private var pointerInside = false
    private var collapseTask: Task<Void, Never>?
    let volume = MediaSlider()
    var onInteraction: (() -> Void)?
    private var compact = false
    private var wideLayout: [NSLayoutConstraint] = []
    private var compactLayout: [NSLayoutConstraint] = []

    func configureLayout(wide: [NSLayoutConstraint], compact: [NSLayoutConstraint], width: CGFloat) {
        wideLayout = wide
        compactLayout = compact
        self.compact = width < 432
        NSLayoutConstraint.activate(self.compact ? compactLayout : wideLayout)
    }

    func adapt(to width: CGFloat) {
        let useCompact = width < 432
        guard useCompact != compact else { return }
        NSLayoutConstraint.deactivate(compact ? compactLayout : wideLayout)
        compact = useCompact
        NSLayoutConstraint.activate(compact ? compactLayout : wideLayout)
    }

    func setVideoNavigationEnabled(_ enabled: Bool) {
        for target in [Target.previousVideo, .nextVideo] {
            (views[target] as? NSButton)?.isEnabled = enabled
            if !enabled {
                if focused == target { focused = .playback }
                if hovered == target { hovered = nil }
            }
        }
        refresh(notify: false)
    }

    var holdsControls: Bool {
        focused != nil || hovered != nil || pointerInside || volumeTracking || volume.isHighlighted
    }

    func register(_ targets: [Target: NSView], volumeAction: Selector, owner: AnyObject) {
        views = targets
        for (target, view) in targets {
            view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                                owner: self, userInfo: ["target": target.rawValue]))
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                       owner: self, userInfo: ["bar": true]))
        volume.minValue = 0
        volume.maxValue = 1
        volume.target = owner
        volume.action = volumeAction
        volume.refusesFirstResponder = true
        volume.isContinuous = true
        volume.trackFillColor = .white
        volume.setAccessibilityLabel("Volume")
    }

    private func showVolume(_ show: Bool) {
        collapseTask?.cancel()
        if show {
            if volumeTray == nil, let host = superview {
                let tray = NSStackView(views: [volume])
                tray.appearance = appearance
                tray.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
                tray.wantsLayer = true
                tray.layer?.cornerRadius = 17
                tray.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
                tray.translatesAutoresizingMaskIntoConstraints = false
                host.addSubview(tray)
                NSLayoutConstraint.activate([
                    tray.leadingAnchor.constraint(equalTo: leadingAnchor),
                    tray.bottomAnchor.constraint(equalTo: topAnchor, constant: 2),
                    tray.widthAnchor.constraint(equalToConstant: 144),
                    tray.heightAnchor.constraint(equalToConstant: 34)
                ])
                tray.addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                                    owner: self, userInfo: ["tray": true]))
                volumeTray = tray
            }
            volumeTray?.isHidden = false
        } else if volumeTray != nil {
            collapseTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                self?.volumeTray?.isHidden = true
            }
        }
    }

    override func mouseEntered(with event: NSEvent) { track(event, entered: true) }
    override func mouseExited(with event: NSEvent) { track(event, entered: false) }

    private func track(_ event: NSEvent, entered: Bool) {
        let info = event.trackingArea?.userInfo
        if let raw = info?["target"] as? Int, let target = Target(rawValue: raw) {
            if (views[target] as? NSButton)?.isEnabled == false { return }
            if entered || hovered == target { hovered = entered ? target : nil }
        } else if info?["tray"] != nil {
            volumeTracking = entered
        } else {
            pointerInside = entered
        }
        refresh()
    }

    func setHover(_ target: Target?) {
        hovered = target
        refresh()
    }

    private func refresh(notify: Bool = true) {
        for (target, view) in views {
            let focus = target == focused
            let hover = target == hovered
            let color: NSColor = focus ? .systemBlue : .white.withAlphaComponent(hover ? 0.9 : 0.38)
            view.layer?.borderWidth = focus ? 3 : (hover ? 1.5 : 0.75)
            view.layer?.borderColor = color.cgColor
            view.layer?.backgroundColor = (hover ? NSColor.darkGray.withAlphaComponent(0.90)
                                                : NSColor.black.withAlphaComponent(0.52)).cgColor
            let scale: CGFloat = hover && target != .timeline ? 1.05 : 1
            let dx = (1 - scale) * view.bounds.width / 2
            view.layer?.setAffineTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: dx, ty: dx))
        }
        showVolume(focused == .volume || hovered == .volume || volumeTracking)
        if notify { onInteraction?() }
    }

    func handleKey(_ event: NSEvent, adjustTime: (Int) -> Void, adjustVolume: (Float) -> Void) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == 48, flags.isEmpty || flags == .shift {
            move(flags.isEmpty ? 1 : -1)
            return true
        }
        guard let target = focused, flags.isEmpty else { return false }
        switch event.keyCode {
        case 53:
            clearFocus()
        case 123, 124:
            move(event.keyCode == 123 ? -1 : 1)
        case 125, 126:
            let direction = event.keyCode == 126 ? 1 : -1
            switch target {
            case .timeline: adjustTime(direction)
            case .volume: adjustVolume(Float(direction) * 0.05)
            default: move(-direction)
            }
        case 36, 76, 49:
            guard !event.isARepeat else { return true }
            if target == .output {
                (views[target] as? AirPlayButton)?.activate()
            } else if let button = views[target == .timeline ? .playback : target] as? NSButton {
                button.performClick(nil)
            }
        default: return false
        }
        return true
    }

    func clearFocus() {
        guard focused != nil else { return }
        focused = nil
        refresh()
    }

    private func move(_ step: Int) {
        let order: [Target] = compact
            ? [.volume, .speed, .endMode, .output, .fullscreen, .previousVideo, .back, .playback, .forward, .nextVideo, .timeline]
            : Target.allCases
        let available = order.filter { (views[$0] as? NSButton)?.isEnabled != false }
        if let focused, let selected = available.firstIndex(of: focused) {
            self.focused = available[(selected + step + available.count) % available.count]
        } else {
            focused = step > 0 ? .playback : .timeline
        }
        refresh()
    }
}
