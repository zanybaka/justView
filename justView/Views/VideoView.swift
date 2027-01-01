import AppKit
import AVFoundation

/// One lifetime per selection. Never created for a photo or a prefetched neighbor.
@MainActor
final class VideoView: NSView {
    let player: AVPlayer
    private let preferences: Preferences
    private let movieLayer: AVPlayerLayer
    private var readyObservation: NSKeyValueObservation?
    private var statusObservation: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var endObserver: NSObjectProtocol?
    private var playbackObservation: NSKeyValueObservation?
    private var jumpObserver: NSObjectProtocol?
    private var timelineLink: CADisplayLink?
    private var displayedSecond: Double?
    var timelineRunning: Bool { timelineLink?.isPaused == false }
    private(set) var cursorHidden = false
    private var hideTask: Task<Void, Never>?
    private var clickOrigin: NSPoint?
    private var pendingClick: Task<Void, Never>?
    private(set) var controls: VideoControlBar?
    private var picker: AirPlayButton?
    private var presenting = false
    private lazy var speed = button(action: #selector(speedMenu))
    private lazy var endModeButton = button(action: #selector(showEndModeMenu), size: 34)
    private let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    private lazy var playButton = button(action: #selector(togglePlay), size: 52)
    private lazy var muteButton = button(action: #selector(toggleMute))
    private lazy var slider = MediaSlider(value: 0, minValue: 0, maxValue: 1, target: self, action: #selector(scrub))
    private lazy var clock = NSTextField(labelWithString: "")
    var onReady: (() -> Void)?
    var onError: ((String) -> Void)?
    var onPlayNext: (() -> Void)?
    var canSwitchVideo: (() -> Bool)?
    var onSwitchVideo: ((VideoDirection) -> Void)?
    private(set) var awaitingNextVideo = false

    init(url: URL, frame: CGRect, preferences: Preferences = Preferences()) {
        self.preferences = preferences
        player = AVPlayer(url: url)
        movieLayer = AVPlayerLayer(player: player)
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        movieLayer.frame = bounds
        movieLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(movieLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var firstFrameDiagnostics: String {
        let item = player.currentItem
        let error = (item?.error as NSError?)?.code ?? 0
        return "item=\(item?.status.rawValue ?? -1) code=\(error) playback=\(player.timeControlStatus.rawValue) "
            + "ready=\(movieLayer.isReadyForDisplay) observing=\(readyObservation != nil)"
    }

    func start(paused: Bool = false) {
        guard let item = player.currentItem else { return }
        readyObservation = movieLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in
                guard let self, self.readyObservation != nil else { return }
                self.readyObservation = nil
                self.onReady?()
                // Keep view construction off the first frame's presentation turn.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.player.currentItem != nil else { return }
                    self.installControls()
                }
            }
        }
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, let item = self.player.currentItem else { return }
                if item.status == .failed {
                    self.fail()
                } else if item.status == .readyToPlay && self.readyObservation != nil {
                    // An audio-only container can be playable but never supply a frame.
                    let tracks = (try? await item.asset.loadTracks(withMediaType: .video)) ?? []
                    for track in tracks {
                        if self.readyObservation == nil || self.player.currentItem == nil { return }
                        if (try? await track.load(.isPlayable)) == true { return }
                    }
                    if self.readyObservation != nil { self.fail() }
                }
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.fail() }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.playbackEnded() }
        }
        // AVPlayerLayer can present the first frame without starting audio or the clock.
        if !paused { player.play() }
    }

    private func playbackEnded() {
        guard player.currentItem != nil else { return }
        cancelSurfaceClick()
        switch preferences.videoEndMode {
        case .stop:
            showControls()
        case .repeatOne:
            seek(0)
            player.play()
        case .next:
            showControls()
            awaitingNextVideo = true
            onPlayNext?()
        }
    }

    private func fail() {
        onError?("The video is damaged or its codec is not supported by macOS.")
        stop()
    }

    func stop() {
        cancelSurfaceClick()
        restoreCursor()
        guard player.currentItem != nil else { return }
        hideTask?.cancel()
        readyObservation = nil
        statusObservation = nil
        onReady = nil
        onError = nil
        onPlayNext = nil
        onSwitchVideo = nil
        canSwitchVideo = nil
        awaitingNextVideo = false
        NotificationCenter.default.removeObserver(self, name: .videoEndModeChanged, object: nil)
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            self.failureObserver = nil
        }
        playbackObservation = nil
        timelineLink?.invalidate()
        timelineLink = nil
        if let jumpObserver {
            NotificationCenter.default.removeObserver(jumpObserver)
            self.jumpObserver = nil
        }
        picker?.disconnect()
        player.pause()
        movieLayer.player = nil
        player.replaceCurrentItem(with: nil)
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview == nil { stop() }
        super.viewWillMove(toSuperview: newSuperview)
    }

    override func setFrameSize(_ newSize: NSSize) {
        controls?.adapt(to: newSize.width)
        super.setFrameSize(newSize)
    }

    func refreshVideoNavigation() {
        controls?.setVideoNavigationEnabled(canSwitchVideo?() == true)
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if controls?.handleKey(event, adjustTime: skip, adjustVolume: changeVolume) == true { return true }
        let flags = event.modifierFlags.intersection([.shift, .command, .control, .option])
        switch (event.keyCode, flags) {
        case (49, []):
            if !event.isARepeat { togglePlay() }
            return true
        case (46, []):
            if !event.isARepeat { toggleMute() }
            return true
        case (123, [.command, .option]), (124, [.command, .option]):
            if !event.isARepeat { onSwitchVideo?(event.keyCode == 123 ? .previous : .next) }
            return true
        case (123, []), (124, []), (123, .shift), (124, .shift):
            skip(event.keyCode == 123 ? -1 : 1)
            return true
        case (125, []), (126, []):
            changeVolume(event.keyCode == 125 ? -0.1 : 0.1)
            return true
        default: return false
        }
    }

    private var duration: Double { player.currentItem?.duration.seconds ?? .nan }

    private func seek(_ seconds: Double) {
        guard seconds.isFinite, duration.isFinite, duration > 0 else { return }
        awaitingNextVideo = false
        let target = CMTime(seconds: min(duration, max(0, seconds)), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    @objc private func togglePlay() {
        awaitingNextVideo = false
        cancelSurfaceClick()
        if player.timeControlStatus == .paused {
            if player.currentTime().seconds >= duration { seek(0) }
            player.play()
        } else {
            player.pause()
        }
        showControls()
    }

    @objc private func toggleMute() {
        player.isMuted.toggle()
        preferences.videoMuted = player.isMuted
        showControls()
    }

    @objc private func scrub() {
        awaitingNextVideo = false
        let target = slider.doubleValue
        if slider.isHighlighted {
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        } else {
            seek(target)
        }
        showControls()
    }

    private func skip(_ direction: Int) {
        seek(player.currentTime().seconds + Double(direction) * 15)
        showControls()
    }

    private func changeVolume(_ delta: Float) {
        player.volume = min(1, max(0, player.volume + delta))
        player.isMuted = false
        preferences.videoVolume = player.volume
        preferences.videoMuted = false
        showControls()
    }

    @objc private func slideVolume(_ sender: NSSlider) {
        changeVolume(Float(sender.doubleValue) - player.volume)
    }

    @objc private func skipBack() { skip(-1) }
    @objc private func skipForward() { skip(1) }
    @objc private func previousVideo() { onSwitchVideo?(.previous) }
    @objc private func nextVideo() { onSwitchVideo?(.next) }
    @objc private func fullScreen() { window?.toggleFullScreen(nil) }

    private func button(action: Selector, size: CGFloat = 36, symbol: String? = nil, label: String = "") -> NSButton {
        let button = RoundButton(title: "", target: self, action: action)
        button.centersSeekDial = action == #selector(skipBack) || action == #selector(skipForward)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = .white
        button.refusesFirstResponder = true
        styleCircle(button, size: size)
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size > 40 ? 22 : 16, weight: .medium)
        if let symbol { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) }
        button.widthAnchor.constraint(equalToConstant: size).isActive = true
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
        return button
    }

    private func styleCircle(_ view: NSView, size: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerRadius = size / 2
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.52).cgColor
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.38).cgColor
        view.layer?.borderWidth = 0.75
    }

    private func rateTitle(_ rate: Float) -> String {
        String(format: "%g×", Double(rate))
    }

    @objc private func speedMenu() {
        let menu = NSMenu(title: "Playback speed")
        for rate in rates {
            let item = menu.addItem(withTitle: rateTitle(rate), action: #selector(chooseSpeed(_:)), keyEquivalent: "")
            item.representedObject = rate
            item.target = self
            item.state = rate == player.defaultRate ? .on : .off
        }
        present(menu, at: speed)
    }

    private func present(_ menu: NSMenu, at button: NSButton) {
        presenting = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: button)
        presenting = false
        showControls()
    }

    @objc private func refreshEndMode() {
        let mode = preferences.videoEndMode
        if mode != .next { awaitingNextVideo = false }
        let label = "When a video ends — " + mode.title
        endModeButton.image = endModeIcon(mode)
        endModeButton.toolTip = label
        endModeButton.setAccessibilityLabel(label)
    }

    private func endModeIcon(_ mode: VideoEndMode) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)),
              let arrow = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .bold)) else { return nil }
        // Center the glyph and disclosure mark as a unit inside the circle.
        let icon = NSImage(size: NSSize(width: 26, height: 18), flipped: false) { rect in
            let width = symbol.size.width + 2 + arrow.size.width
            let start = rect.midX - width / 2
            symbol.draw(at: NSPoint(x: start, y: rect.midY - symbol.size.height / 2),
                        from: .zero, operation: .sourceOver, fraction: 1)
            arrow.draw(at: NSPoint(x: start + symbol.size.width + 2, y: rect.midY - arrow.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        icon.isTemplate = true
        return icon
    }

    func endModeMenu() -> NSMenu {
        let menu = NSMenu(title: "When a video ends")
        let selected = preferences.videoEndMode
        for mode in VideoEndMode.allCases {
            let item = menu.addItem(withTitle: mode.title, action: #selector(chooseEndMode(_:)), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)
            item.representedObject = mode.rawValue
            item.state = mode == selected ? .on : .off
        }
        return menu
    }

    @objc private func showEndModeMenu() {
        present(endModeMenu(), at: endModeButton)
    }

    @objc private func chooseEndMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = VideoEndMode(rawValue: raw) else { return }
        preferences.videoEndMode = mode
    }

    @objc func chooseSpeed(_ sender: NSMenuItem) {
        guard let rate = sender.representedObject as? Float, rates.contains(rate) else { return }
        let playing = player.timeControlStatus != .paused
        player.defaultRate = rate
        preferences.videoRate = rate
        if playing { player.rate = rate }
        speed.title = rateTitle(rate)
        showControls()
    }

    private func installControls() {
        slider.drawsHoverBackground = false
        slider.refusesFirstResponder = true
        slider.isContinuous = true
        slider.setAccessibilityLabel("Playback position")
        clock.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        clock.textColor = .white
        let bar = VideoControlBar()
        bar.appearance = NSAppearance(named: .darkAqua)
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        controls = bar
        let back = button(action: #selector(skipBack), symbol: "gobackward.15", label: "Back 15 seconds")
        let next = button(action: #selector(skipForward), symbol: "goforward.15", label: "Forward 15 seconds")
        let expand = button(action: #selector(fullScreen), symbol: "arrow.up.left.and.arrow.down.right", label: "Full screen")
        let previousMovie = button(action: #selector(previousVideo), symbol: "backward.end.fill", label: "Previous video")
        let nextMovie = button(action: #selector(nextVideo), symbol: "forward.end.fill", label: "Next video")
        previousMovie.toolTip = "Previous video (⌥⌘←)"
        nextMovie.toolTip = "Next video (⌥⌘→)"
        let actions = NSStackView(views: [previousMovie, back, playButton, next, nextMovie])
        actions.spacing = 8
        speed.imagePosition = .noImage
        speed.font = .systemFont(ofSize: 11, weight: .semibold)
        speed.title = rateTitle(player.defaultRate)
        speed.toolTip = "Playback speed"
        speed.setAccessibilityLabel("Playback speed")
        NotificationCenter.default.addObserver(self, selector: #selector(refreshEndMode),
                                               name: .videoEndModeChanged, object: nil)
        refreshEndMode()
        let output = AirPlayButton(player: player, drawsHoverBackground: false)
        output.onPresentation = { [weak self] visible in
            self?.presenting = visible
            self?.showControls()
        }
        picker = output
        styleCircle(output, size: 36)
        let timeline = NSStackView(views: [slider, clock])
        timeline.spacing = 12
        timeline.edgeInsets = NSEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        styleCircle(timeline, size: 34)
        slider.trackFillColor = .white
        clock.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [actions, timeline, muteButton, speed, output, expand, endModeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
        }
        bar.register([.volume: muteButton, .speed: speed, .back: back, .playback: playButton,
                      .previousVideo: previousMovie, .nextVideo: nextMovie,
                      .forward: next, .output: output, .fullscreen: expand, .endMode: endModeButton, .timeline: timeline],
                     volumeAction: #selector(slideVolume(_:)), owner: self)
        bar.onInteraction = { [weak self] in self?.showControls() }
        refreshVideoNavigation()
        let preferredWidth = bar.widthAnchor.constraint(equalToConstant: 540)
        preferredWidth.priority = .defaultLow
        NSLayoutConstraint.activate([
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -22),
            bar.centerXAnchor.constraint(equalTo: centerXAnchor),
            bar.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -16),
            preferredWidth,
            actions.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            actions.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -48),
            speed.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            expand.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            output.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            output.widthAnchor.constraint(equalToConstant: 36),
            output.heightAnchor.constraint(equalToConstant: 36),
            timeline.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            timeline.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            timeline.heightAnchor.constraint(equalToConstant: 34),
        ])
        bar.configureLayout(wide: [
            bar.heightAnchor.constraint(equalToConstant: 100),
            muteButton.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            muteButton.centerYAnchor.constraint(equalTo: actions.centerYAnchor),
            speed.leadingAnchor.constraint(equalTo: muteButton.trailingAnchor, constant: 10),
            expand.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            output.trailingAnchor.constraint(equalTo: expand.leadingAnchor, constant: -10),
            endModeButton.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            endModeButton.centerYAnchor.constraint(equalTo: timeline.centerYAnchor),
            timeline.leadingAnchor.constraint(equalTo: endModeButton.trailingAnchor, constant: 10),
        ], compact: [
            bar.heightAnchor.constraint(equalToConstant: 148),
            muteButton.topAnchor.constraint(equalTo: bar.topAnchor),
            muteButton.centerXAnchor.constraint(equalTo: bar.centerXAnchor, constant: -96),
            speed.centerXAnchor.constraint(equalTo: bar.centerXAnchor, constant: -48),
            endModeButton.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            endModeButton.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            output.centerXAnchor.constraint(equalTo: bar.centerXAnchor, constant: 48),
            expand.centerXAnchor.constraint(equalTo: bar.centerXAnchor, constant: 96),
            timeline.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
        ], width: bounds.width)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
                                       owner: self, userInfo: nil))
        // The link follows this view between displays and is created only after the first frame.
        let link = displayLink(target: self, selector: #selector(updateTimeline))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        timelineLink = link
        playbackObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem != nil else { return }
                self.updateControls()
            }
        }
        jumpObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.timeJumpedNotification, object: player.currentItem, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateTimeline() }
        }
        showControls()
    }

    private func cancelSurfaceClick() {
        clickOrigin = nil
        pendingClick?.cancel()
        pendingClick = nil
    }

    private func isVideoSurface(_ event: NSEvent) -> Bool {
        // Child controls can forward unhandled events along the responder chain.
        guard let window, window.attachedSheet == nil, !presenting,
              let parent = superview else { return false }
        return hitTest(parent.convert(event.locationInWindow, from: nil)) === self
    }

    // AppKit delivers tap-to-click and physical clicks through the same events.
    override func mouseDown(with event: NSEvent) {
        cancelSurfaceClick()
        guard isVideoSurface(event) else { return }
        if event.clickCount == 1 {
            clickOrigin = event.locationInWindow
        } else if event.clickCount == 2 {
            toggleSurfaceFullScreen()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = clickOrigin else { return }
        let point = event.locationInWindow
        if hypot(point.x - origin.x, point.y - origin.y) > 4 { clickOrigin = nil }
    }

    override func mouseUp(with event: NSEvent) {
        defer { clickOrigin = nil }
        guard clickOrigin != nil, event.clickCount == 1, isVideoSurface(event) else { return }
        controls?.clearFocus()
        let wasPaused = player.timeControlStatus == .paused
        // The second mouseDown cancels this before playback or audio changes.
        pendingClick = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval)) } catch { return }
            guard let self, let window = self.window, window.attachedSheet == nil,
                  !self.presenting, self.player.currentItem != nil,
                  (self.player.timeControlStatus == .paused) == wasPaused else { return }
            self.togglePlay()
        }
    }

    override func smartMagnify(with event: NSEvent) {
        guard isVideoSurface(event) else { return }
        cancelSurfaceClick()
        toggleSurfaceFullScreen()
    }

    private func toggleSurfaceFullScreen() {
        controls?.clearFocus()
        showControls()
        fullScreen()
    }

    override func mouseMoved(with event: NSEvent) { showControls() }
    override func mouseEntered(with event: NSEvent) { showControls() }
    override func mouseExited(with event: NSEvent) { restoreCursor() }

    func restoreCursor() {
        guard cursorHidden else { return }
        NSCursor.setHiddenUntilMouseMoves(false)
        cursorHidden = false
    }

    private func hideCursorIfNeeded() {
        guard let window, window.isKeyWindow, window.styleMask.contains(.fullScreen),
              window.attachedSheet == nil,
              visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
        cursorHidden = true
    }

    func showControls() {
        restoreCursor()
        guard let controls else { return }
        controls.isHidden = false
        updateControls()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, !self.presenting, !self.slider.isHighlighted,
                  self.controls?.holdsControls == false, self.player.timeControlStatus != .paused else { return }
            self.controls?.isHidden = true
            self.timelineLink?.isPaused = true
            self.hideCursorIfNeeded()
        }
    }

    private func updateControls() {
        let status = player.timeControlStatus
        if status == .paused {
            restoreCursor()
            controls?.isHidden = false
        }
        timelineLink?.isPaused = status != .playing || controls?.isHidden != false
        guard controls?.isHidden == false else { return }
        let paused = status == .paused
        playButton.image = NSImage(systemSymbolName: paused ? "play.fill" : "pause.fill",
                                   accessibilityDescription: paused ? "Play" : "Pause")
        muteButton.image = NSImage(systemSymbolName: player.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                   accessibilityDescription: player.isMuted ? "Unmute" : "Mute")
        muteButton.toolTip = player.isMuted ? "Muted" : "Volume: \(Int((player.volume * 100).rounded()))%"
        if let volume = controls?.volume, !volume.isHighlighted {
            volume.doubleValue = player.isMuted ? 0 : Double(player.volume)
        }
        updateTimeline()
    }

    @objc private func updateTimeline() {
        guard controls?.isHidden == false else { return }
        let total = duration
        let dragging = slider.isHighlighted
        let current = dragging ? slider.doubleValue : player.currentTime().seconds
        guard total.isFinite, current.isFinite, total > 0 else { return }
        if slider.maxValue != total {
            slider.maxValue = total
            displayedSecond = nil
        }
        if !dragging { slider.doubleValue = current }
        let second = current.rounded(.down)
        guard second != displayedSecond else { return }
        displayedSecond = second
        clock.stringValue = VideoInfoLoader.timestamp(current) + " / " + VideoInfoLoader.timestamp(total)
    }
}

private final class RoundButton: NSButton {
    var centersSeekDial = false

    // The arrowhead extends above the SF Symbol's dial. Center the dial and
    // number, leaving the button, hit area and focus ring in their original frame.
    override func draw(_ dirtyRect: NSRect) {
        guard centersSeekDial, let context = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        let scale = window?.backingScaleFactor ?? 1
        context.saveGState()
        context.translateBy(x: scale >= 2 ? 0.5 : 0, y: isFlipped ? -1 : 1)
        super.draw(dirtyRect)
        context.restoreGState()
    }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
}
