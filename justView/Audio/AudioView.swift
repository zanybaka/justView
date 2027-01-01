import AppKit

enum AudioOpenKind { case file, folder, playlist }

@MainActor
final class AudioView: NSView {
    override var isFlipped: Bool { true }
    private(set) var style = AudioStyle.saved
    private var minimal: Bool { style == .minimal }
    private let background = AudioCanvas()
    let bars = AudioBars()
    private var renderedRevision: Int?
    private var renderedStyle: AudioStyle?
    private(set) var motion = AudioMotion.still
    private var smooth = [CGFloat]()
    private var lastDraw: CFTimeInterval?
    private var reduceObserver: NSObjectProtocol?
    private var effectiveMotion: AudioMotion {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .still : motion
    }
    var onOpenURLs: (([URL]) -> Void)?
    var chooseSource: ((AudioOpenKind) -> Void)?
    let playback: AudioPlayback
    private(set) lazy var list = AudioList(playback)
    private let openButton = AudioTextButton("folder", "Open", 16, text: "Open")
    private let visual = AudioButton("circle.lefthalf.filled", "Appearance")
    private let fullscreen = AudioButton("arrow.up.left.and.arrow.down.right", "Full screen")
    private let panel = AudioButton("list.bullet", "Toggle list")
    private let name = audioLabel(46, .bold)
    private let artist = audioLabel(14, .semibold)
    private let artwork = NSImageView()
    private let elapsed = audioLabel(13, .medium)
    private let total = audioLabel(13, .medium)
    private let timeline = MediaSlider()
    private let prev = AudioButton("backward.end.fill", "Previous track", 19)
    private let back = AudioButton("gobackward.15", "Back 15 seconds", 23)
    private let play = AudioButton("play.fill", "Play", 26)
    private let forward = AudioButton("goforward.15", "Forward 15 seconds", 23)
    private let next = AudioButton("forward.end.fill", "Next track", 19)
    private let volume = AudioButton("speaker.wave.2.fill", "Volume", 18)
    private let speed = AudioButton("speedometer", "Playback speed")
    let favourite = AudioButton("heart", "Add to Favourites", 19)
    private let notice = audioLabel(13, .medium)
    private var noticeTask: Task<Void, Never>?
    private var route: AirPlayButton?
    private var keys: Any?
    private var popover: NSPopover?
    private var transport: [AudioButton] { [prev, back, play, forward, next, volume, speed, favourite] }
    private var allButtons: [AudioButton] { [openButton, visual, fullscreen, panel] + transport }
    override var acceptsFirstResponder: Bool { true }

    override convenience init(frame: NSRect) { self.init(frame: frame, library: AudioLibrary()) }

    init(frame: NSRect, library: AudioLibrary) {
        playback = AudioPlayback(library: library)
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
        layer?.masksToBounds = true
        background.wantsLayer = true
        bars.wantsLayer = true
        [background, bars, list, name, artist, artwork, elapsed, total, timeline, notice].forEach(addSubview)
        allButtons.forEach(addSubview)
        notice.isHidden = true
        notice.alignment = .center
        notice.wantsLayer = true
        notice.layer?.cornerRadius = 15
        notice.layer?.masksToBounds = true
        notice.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        notice.textColor = .white
        for label in [elapsed, total] {
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        }
        total.alignment = .right
        artist.textColor = .secondaryLabelColor
        artwork.wantsLayer = true
        artwork.layer?.cornerRadius = 17
        artwork.layer?.masksToBounds = true
        artwork.imageScaling = .scaleProportionallyUpOrDown
        timeline.minValue = 0
        timeline.maxValue = 1
        timeline.isContinuous = true
        timeline.target = self
        timeline.action = #selector(scrub)
        timeline.setAccessibilityLabel("Playback position")
        speed.imagePosition = .noImage
        openButton.handler = { [weak self] in self?.openMenu() }
        visual.handler = { [weak self] in self?.styleMenu() }
        fullscreen.handler = { [weak self] in self?.window?.toggleFullScreen(nil) }
        panel.handler = { [weak self] in self?.toggleList() }
        list.collapse.handler = panel.handler
        list.onOpen = openButton.handler
        list.onSourceReturn = { [weak self] in self?.toggleFavourites() }
        list.message = { [weak self] in self?.showMessage($0) }
        prev.handler = { [weak self] in self?.playback.step(-1) }
        next.handler = { [weak self] in self?.playback.step(1) }
        play.handler = { [weak self] in self?.playback.toggle() }
        back.handler = { [weak self] in self?.seekBy(-15) }
        forward.handler = { [weak self] in self?.seekBy(15) }
        volume.handler = { [weak self] in self?.volumePanel() }
        speed.handler = { [weak self] in self?.rates() }
        favourite.handler = { [weak self] in
            guard let self, let current = self.playback.queue?.current else { return }
            self.list.toggleFavourite(current)
        }
        playback.onChange = { [weak self] in self?.refresh() }
        playback.onSource = { [weak self] in self?.list.load($0) }
        playback.onMessage = { [weak self] in self?.showMessage($0) }
        playback.onProgress = { [weak self] in self?.progress($0, $1) }
        motion = AudioMotion(rawValue: playback.library.setting("motion") ?? "") ?? .still
        reduceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.configureMotion() }
        }
        applyStyle(style, persist: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func open(_ url: URL) {
        notice.isHidden = true
        list.isHidden = playback.library.setting("sidebarHidden") == "1"
        volume.symbol(playback.player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", "Volume", 18)
        list.reset()
        playback.open(url)
        if route == nil {
            let route = AirPlayButton(player: playback.player)
            addSubview(route)
            self.route = route
        }
        needsLayout = true
    }

    func close() {
        if let reduceObserver { NSWorkspace.shared.notificationCenter.removeObserver(reduceObserver) }
        reduceObserver = nil
        popover?.close()
        noticeTask?.cancel()
        list.reset()
        route?.disconnect()
        playback.close()
        removeKeys()
    }

    func applyStyle(_ newStyle: AudioStyle, persist: Bool = true) {
        style = newStyle
        if persist { UserDefaults.standard.set(style.rawValue, forKey: AudioStyle.key) }
        appearance = minimal ? nil : NSAppearance(named: .darkAqua)
        list.applyStyle(minimal)
        let tint: NSColor = minimal ? .labelColor : .white
        for button in allButtons {
            button.contentTintColor = tint
            button.fill = nil
        }
        for button in [openButton, visual, fullscreen, panel, speed] {
            button.fill =
                minimal
                ? NSColor.labelColor.withAlphaComponent(0.065) : NSColor.black.withAlphaComponent(0.35)
        }
        play.fill = minimal ? .controlAccentColor : .white
        play.contentTintColor =
            minimal ? .white : NSColor(srgbRed: 0.06, green: 0.15, blue: 0.2, alpha: 1)
        timeline.trackFillColor = minimal ? .controlAccentColor : .white
        configureMotion()
    }

    func setMotion(_ mode: AudioMotion) {
        motion = mode
        playback.library.set("motion", mode.rawValue)
        configureMotion()
    }

    private func configureMotion() {
        lastDraw = nil
        smooth = []
        renderedStyle = nil
        background.animated = effectiveMotion != .still
        playback.configureVisual(motion: effectiveMotion, landscape: style.isLandscape)
        refresh()
    }

    private func refresh() {
        if !playback.playing { lastDraw = nil }
        let url = playback.queue?.url
        let current = playback.queue?.current
        let cached = list.cachedTags(for: current)
        let tags = playback.visualReady ? playback.tags : cached ?? AudioTags()
        if playback.visualReady || cached != nil || name.stringValue.isEmpty {
            name.stringValue =
                tags.title ?? url?.deletingPathExtension().lastPathComponent
                ?? (playback.queue == nil ? "Audio" : "No tracks")
            name.toolTip = url?.lastPathComponent
            artist.stringValue = [tags.artist, url?.pathExtension.uppercased()].compactMap { $0 }.joined(
                separator: "   ·   ")
        }
        window?.representedURL = url
        window?.title = url?.lastPathComponent ?? "justView"
        if playback.visualReady || url == nil && !playback.loading,
            renderedRevision != playback.revision || renderedStyle != style
                || (effectiveMotion == .still && !style.isLandscape && bars.values != playback.levels)
        {
            presentVisual(tags)
        }
        favourite.setFavourite(current.flatMap { playback.queue?.isFavourite($0) } ?? false, size: 19)
        play.symbol(
            playback.playing ? "pause.fill" : "play.fill", playback.playing ? "Pause" : "Play", 26)
        speed.title = String(format: "%g×", playback.rate)
        for button in [prev, back, play, forward, next] { button.isEnabled = url != nil }
        favourite.isEnabled = url != nil && !playback.loading
        list.refresh()
        needsLayout = true
    }

    private func presentVisual(_ tags: AudioTags) {
        if renderedRevision != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for surface in [background as NSView, bars, artwork] {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.20
                surface.layer?.add(fade, forKey: "audioCrossfade")
            }
        }
        if renderedRevision != playback.revision { smooth = [] }
        renderedRevision = playback.revision
        renderedStyle = style
        background.style = style
        background.cover = tags.art
        if style.isLandscape {
            bars.values = []
        } else if effectiveMotion == .still {
            bars.values = tags.art == nil ? playback.levels : []
        } else {
            bars.values = smooth
        }
        artwork.image =
            style.isLandscape || effectiveMotion != .still
            ? nil : tags.art.map { NSImage(cgImage: $0, size: .zero) }
    }

    private func progress(_ seconds: Double, _ duration: Double) {
        if playback.motion != .still { animate(at: seconds) }
        elapsed.stringValue = audioTime(seconds)
        total.stringValue = audioTime(duration)
        timeline.isEnabled = duration > 0
        if !timeline.isHighlighted { timeline.doubleValue = duration > 0 ? seconds / duration : 0 }
    }
    private func animate(at seconds: Double) {
        guard playback.playing, playback.player.timeControlStatus == .playing,
            let window, window.occlusionState.contains(.visible), !window.isMiniaturized
        else {
            lastDraw = nil
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(0.12, now - (lastDraw ?? now - 0.04))
        guard dt >= (style.isLandscape ? 1.0 / 25 : 1.0 / 35) else { return }
        lastDraw = now
        let live = playback.motion == .live
        if let next = playback.spectrum?.bands(at: seconds) {
            if smooth.count != next.count { smooth = next }
            for i in next.indices {
                let attack = next[i] > smooth[i]
                let tau = live ? (attack ? 0.035 : 0.18) : (attack ? 0.32 : 0.85)
                let neighbours = next[max(0, i - 2)...min(i + 2, next.count - 1)]
                let value = live ? next[i] : neighbours.reduce(0, +) / CGFloat(neighbours.count)
                smooth[i] += (value - smooth[i]) * (1 - exp(-dt / tau))
            }
        }
        if style.isLandscape {
            let bass = smooth.prefix(12).reduce(0, +) / 12
            background.advance(seconds: dt, bass: bass)
        } else if !smooth.isEmpty {
            bars.values = smooth
        }
    }

    @objc private func scrub() { playback.seek(timeline.doubleValue * playback.duration) }
    private func seekBy(_ delta: Double) {
        playback.seek(playback.player.currentTime().seconds + delta)
    }
    private func showMessage(_ text: String) {
        noticeTask?.cancel()
        notice.stringValue = text
        notice.toolTip = text
        notice.isHidden = false
        needsLayout = true
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self?.notice.isHidden = true }
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        guard w > 200, h > 200 else { return }
        background.frame = bounds
        let big = w >= 1280 && h >= 760
        let margin: CGFloat = big ? min(78, w * 0.045) : max(18, w * 0.026)
        let pane = min(530, max(345, w * (big ? 0.34 : 0.39)))
        let top: CGFloat = big ? 87 : 67
        let side: CGFloat = big ? 38 : 20
        let area = list.isHidden ? w : w - pane - side
        let width = min(860, area - 2 * margin)
        let x = (area - width) / 2
        let mid = x + width / 2
        list.frame = NSRect(x: w - side - pane, y: top, width: pane, height: h - top - side)
        openButton.frame = NSRect(x: side, y: side * 0.7, width: 102, height: 36)
        for (i, b) in [panel, fullscreen, visual].enumerated() {
            b.frame = NSRect(x: w - side - 36 - 44 * CGFloat(i), y: side * 0.7, width: 36, height: 36)
        }
        let y = h - (big ? 101 : 59)
        let compact = width < 474
        let diameter: CGFloat = big ? 72 : compact ? 46 : 58
        let gap: CGFloat = big ? 55 : compact ? 35 : 44
        let origin = x + gap * 2 + diameter / 2
        for (i, b) in [prev, back, play, forward, next].enumerated() {
            let size: CGFloat = i == 2 ? diameter : gap
            let offset = CGFloat(i - 2) * gap + (i == 2 ? 0 : (i < 2 ? -1 : 1) * (diameter - gap) / 2)
            b.frame = NSRect(x: origin + offset - size / 2, y: y - size / 2, width: size, height: size)
        }
        let unit: CGFloat = compact ? 34 : 44
        for (i, b) in [favourite, speed, volume].enumerated() {
            b.frame = NSRect(x: x + width - unit * CGFloat(i + 1), y: y - 17, width: unit, height: 34)
        }
        route?.frame = NSRect(x: x + width - 3 * unit - 37, y: y - 18, width: 36, height: 36)
        route?.isHidden = (route?.frame.minX ?? 0) < next.frame.maxX
        let line = y - diameter / 2 - (big ? 41 : 29)
        let timeWidth: CGFloat = 63
        elapsed.frame = NSRect(x: x, y: line - 9, width: timeWidth, height: 19)
        total.frame = NSRect(x: x + width - timeWidth, y: line - 9, width: timeWidth, height: 19)
        timeline.frame = NSRect(
            x: x + timeWidth + 3, y: line - 12, width: width - 2 * timeWidth - 6, height: 25)
        let limit: CGFloat = big ? 78 : 55
        let base = NSFont.systemFont(ofSize: limit, weight: .bold)
        let natural = (name.stringValue as NSString).size(withAttributes: [.font: base]).width
        let font = floor(max(big ? 35 : 26, min(limit, limit * (width - 26) / max(1, natural))))
        name.font = .systemFont(ofSize: font, weight: .bold)
        let textY = line - limit * 1.25 - (big ? 33 : 22)
        name.frame = NSRect(x: x - 2, y: textY + (limit - font) * 0.45, width: width + 4, height: font * 1.25)
        artist.frame = NSRect(x: x, y: textY - 27, width: width, height: 23)
        let available = textY - 55 - top
        let length = max(0, min(available, width, big ? 435 : 310))
        let waveHeight = max(0, min(available * 0.39, big ? 154 : 106))
        bars.frame = CGRect(x: x, y: top + (available - waveHeight) / 2, width: width, height: waveHeight)
        artwork.isHidden = length < 40
        artwork.frame = NSRect(
            x: list.isHidden ? mid - length / 2 : x, y: top + max(0, (available - length) / 2),
            width: length, height: length)
        artist.alignment = list.isHidden ? .center : .left
        name.alignment = artist.alignment
        notice.frame = NSRect(x: mid - min(210, width / 2), y: top, width: min(420, width), height: 30)
    }

    private func toggleList() {
        list.isHidden.toggle()
        playback.library.set("sidebarHidden", list.isHidden ? "1" : "0")
        window?.makeFirstResponder(self)
        needsLayout = true
        if !list.isHidden {
            layoutSubtreeIfNeeded()
            list.refresh(center: true)
        }
    }
    private func toggleFavourites() {
        playback.edit { $0.toggleFavourites() }
        if list.isHidden { toggleList() }
        list.refresh(center: true)
    }
    private func menu(_ sender: NSView, _ items: [String], selected: String? = nil, action: Selector) {
        let menu = NSMenu()
        for (i, text) in items.enumerated() {
            let item = menu.addItem(withTitle: text, action: action, keyEquivalent: "")
            item.tag = i
            item.target = self
            if text == selected { item.state = .on }
        }
        menu.popUp(
            positioning: nil, at: .init(x: sender.frame.minX, y: sender.frame.maxY + 5), in: self)
    }
    private func openMenu() {
        var choices = ["File…", "Audio Folder…", "Playlist…"]
        if let q = playback.queue {
            choices.append(
                q.showingFavourites ? "Back to \(q.source.name)" : "Favourites (\(q.favourites.count))")
        }
        let history = playback.library.history()
        let sourceMenu = NSMenu()
        for (i, title) in choices.enumerated() {
            let item = sourceMenu.addItem(withTitle: title, action: #selector(openChoice), keyEquivalent: "")
            item.tag = i
            item.target = self
            if i == 3 { item.image = NSImage(systemSymbolName: "heart", accessibilityDescription: nil) }
        }
        if !history.isEmpty {
            let recent = NSMenu()
            for url in history {
                let item = recent.addItem(
                    withTitle: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = url
                item.toolTip = url.path
            }
            sourceMenu.addItem(.separator())
            sourceMenu.addItem(withTitle: "Recent Audio", action: nil, keyEquivalent: "").submenu = recent
        }
        sourceMenu.popUp(
            positioning: nil, at: .init(x: openButton.frame.minX, y: openButton.frame.maxY + 5), in: self)
    }
    @objc private func openRecent(_ item: NSMenuItem) {
        if let url = item.representedObject as? URL { open(url) }
    }
    @objc private func openChoice(_ item: NSMenuItem) {
        if item.tag == 3 {
            if let q = playback.queue, q.favourites.isEmpty && !q.showingFavourites {
                showMessage("Click a heart to add a track")
            } else {
                toggleFavourites()
            }
        } else {
            chooseSource?([.file, .folder, .playlist][item.tag])
        }
    }
    private func styleMenu() {
        let menu = NSMenu()
        for (i, style) in AudioStyle.allCases.enumerated() {
            let item = menu.addItem(withTitle: style.rawValue, action: #selector(setVisual), keyEquivalent: "")
            item.tag = i
            item.target = self
            item.state = style == self.style ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Visualization"))
        for (i, mode) in AudioMotion.allCases.enumerated() {
            let item = menu.addItem(
                withTitle: mode.rawValue, action: #selector(chooseMotion), keyEquivalent: "")
            item.tag = i
            item.target = self
            item.state = mode == motion ? .on : .off
        }
        menu.popUp(positioning: nil, at: .init(x: visual.frame.minX, y: visual.frame.maxY + 5), in: self)
    }
    @objc private func chooseMotion(_ item: NSMenuItem) { setMotion(AudioMotion.allCases[item.tag]) }
    @objc private func setVisual(_ item: NSMenuItem) { applyStyle(AudioStyle.allCases[item.tag]) }
    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    private func rates() {
        menu(
            speed, Self.speeds.map { String(format: "%g×", $0) }, selected: speed.title,
            action: #selector(setSpeed))
    }
    @objc private func setSpeed(_ item: NSMenuItem) { playback.setRate(Self.speeds[item.tag]) }
    private func volumePanel() {
        let pop = NSPopover()
        pop.behavior = .transient
        let vc = NSViewController()
        vc.view = NSView(frame: .init(x: 0, y: 0, width: 186, height: 48))
        let slider = MediaSlider(
            value: Double(playback.player.volume), minValue: 0, maxValue: 1, target: self,
            action: #selector(setVolume))
        slider.frame = NSRect(x: 12, y: 12, width: 162, height: 24)
        slider.setAccessibilityLabel("Volume")
        vc.view.addSubview(slider)
        pop.contentViewController = vc
        popover = pop
        pop.show(relativeTo: volume.bounds, of: volume, preferredEdge: .maxY)
    }
    @objc private func setVolume(_ slider: NSSlider) {
        playback.setVolume(slider.floatValue)
        volume.symbol(
            slider.floatValue == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", "Volume", 18)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeKeys()
        guard window != nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                window.attachedSheet == nil,
                !(window.firstResponder is NSTextView), self.handle(event)
            else { return event }
            return nil
        }
    }
    private func removeKeys() {
        if let keys {
            NSEvent.removeMonitor(keys)
            self.keys = nil
        }
    }
    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command {
            switch event.keyCode {
            case 123: playback.step(-1)
            case 124: playback.step(1)
            case 6: playback.edit { $0.undo() }
            case 3:
                if list.isHidden { toggleList() }
                list.toggleSearch()
            default: return false
            }
            return true
        }
        if modifiers == [.command, .control], event.keyCode == 3 {
            window?.toggleFullScreen(nil)
            return true
        }
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case 49:
            if let button = window?.firstResponder as? AudioButton {
                if !event.isARepeat { button.performClick(nil) }
            } else if !event.isARepeat {
                playback.toggle()
            }
        case 123: seekBy(-15)
        case 124: seekBy(15)
        case 125, 126:
            if list.isHidden { toggleList() }
            window?.makeFirstResponder(self)
            list.moveCursor(event.keyCode == 125 ? 1 : -1)
        case 36, 76:
            if let button = window?.firstResponder as? AudioButton {
                button.performClick(nil)
                return true
            }
            list.activateCursor()
        case 3: if !event.isARepeat { window?.toggleFullScreen(nil) }
        case 37: if !event.isARepeat { toggleList() }
        case 53:
            if event.isARepeat { return true }
            if list.searching {
                list.toggleSearch()
            } else if window?.styleMask.contains(.fullScreen) == true {
                window?.toggleFullScreen(nil)
            } else if list.isHidden {
                toggleList()
            } else {
                window?.performClose(nil)
            }
        default: return false
        }
        return true
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { window?.toggleFullScreen(nil) }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard
            let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty
        else { return false }
        onOpenURLs?(urls)
        return true
    }
}
