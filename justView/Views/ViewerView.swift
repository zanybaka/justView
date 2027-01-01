import AppKit
import QuartzCore

@MainActor
final class ViewerView: NSView {
    var onOpenURLs: (([URL]) -> Void)?
    private let session: SessionController
    private(set) var videoView: VideoView?
    private lazy var videoVolume = session.preferences.videoVolume
    private lazy var videoMuted = session.preferences.videoMuted
    private lazy var videoPlaybackRate = session.preferences.videoRate
    private var videoPausedWhileBrowsing = false
    private let imageLayer = CALayer()
    private var svgFrame = CGRect.zero
    private let gifPlayer = AnimatedGIFPlayer()
    private var tiledLayer: ImageTiledLayer?
    private var noticeLabel: NSTextField?
    /// File the zoom/pan state belongs to; kept when the same file gets a sharper bitmap.
    private var shownURL: URL?
    private var imageLayerURL: URL?
    private var gifURL: URL?
    private var occlusionToken: NSObjectProtocol?
    private var userScale: CGFloat?
    private var panOffset = CGPoint.zero
    private var observationTokens: [NSObjectProtocol] = []

    init(session: SessionController) {
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.actions = [
            "contents": NSNull(),
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
        ]
        layer?.addSublayer(imageLayer)
        registerForDraggedTypes([.fileURL])
        observationTokens = [
            NotificationCenter.default.addObserver(
                forName: .sessionDidChangeCurrentURL,
                object: session,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if notification.userInfo?[SessionController.manualNavigationKey] as? Bool != true {
                        self.videoPausedWhileBrowsing = false
                    } else if let video = self.videoView {
                        // Photos have no player, so they leave the last playback state intact.
                        self.videoPausedWhileBrowsing = video.player.timeControlStatus == .paused
                    }
                    self.stopVideo()
                    self.redraw()
                }
            },
            NotificationCenter.default.addObserver(
                forName: .sessionDidUpdateDisplay,
                object: session,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.redraw() }
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        observationTokens.forEach { NotificationCenter.default.removeObserver($0) }
        if let occlusionToken {
            NotificationCenter.default.removeObserver(occlusionToken)
        }
    }

    override var acceptsFirstResponder: Bool { true }

    override func accessibilityLabel() -> String? {
        if session.errorMessage != nil {
            return "Image viewer, cannot display file"
        }
        if session.isVideo { return "Video viewer" }
        if session.displayedImage != nil {
            return "Image viewer"
        }
        return "Image viewer, no file open"
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .image
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeOcclusion()
        applyTransform()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyTransform()
    }

    override func layout() {
        super.layout()
        applyTransform()
    }

    func windowDidResize() {
        if userScale == nil {
            applyTransform()
        }
    }

    override func keyDown(with event: NSEvent) {
        if ViewerKeyboardShortcuts.isEscapeKey(event) {
            // A held Escape must not close the window as the transition ends.
            guard !event.isARepeat else { return }
            switch ViewerKeyboardShortcuts.escapeAction(
                infoVisible: InfoPanelController.existing?.isVisible == true,
                sheetAttached: window?.attachedSheet != nil,
                fullScreen: window?.styleMask.contains(.fullScreen) == true
            ) {
            case .exitFullScreen:
                videoView?.controls?.clearFocus()
                window?.toggleFullScreen(nil)
            case .closeInfo:
                InfoPanelController.existing?.closePanel()
            case .closeWindow:
                if videoView?.handleKey(event) != true { window?.performClose(nil) }
            case .passThrough:
                super.keyDown(with: event)
            }
            return
        }
        if videoView?.handleKey(event) == true { return }
        if ViewerKeyboardShortcuts.shouldToggleInfo(event) {
            toggleInfoPanel(nil)
            return
        }
        if ViewerKeyboardShortcuts.shouldToggleFullScreen(event) {
            enterFullScreen(nil)
            return
        }
        if ViewerKeyboardShortcuts.shouldMoveCurrentToTrash(event),
           window?.attachedSheet == nil {
            session.moveCurrentFileToTrash()
            return
        }
        switch event.keyCode {
        case 123: session.goPrevious()
        case 124: session.goNext()
        default:
            super.keyDown(with: event)
        }
    }

    @objc func zoomIn(_ sender: Any?) {
        zoom(by: 1.1, anchor: defaultZoomAnchor())
    }

    @objc func zoomOut(_ sender: Any?) {
        zoom(by: 1 / 1.1, anchor: defaultZoomAnchor())
    }

    @objc func actualSize(_ sender: Any?) {
        guard session.displayedImage != nil else { return }
        userScale = 1
        applyTransform()
    }

    @objc func zoomToFit(_ sender: Any?) {
        userScale = nil
        panOffset = .zero
        applyTransform()
    }

    @objc func toggleInfoPanel(_ sender: Any?) {
        guard session.canShowInfoPanel() else { return }
        InfoPanelController.shared.toggle(for: session.currentURL)
    }

    @objc func enterFullScreen(_ sender: Any?) {
        window?.toggleFullScreen(nil)
    }

    override func mouseDragged(with event: NSEvent) {
        panOffset.x += event.deltaX
        panOffset.y -= event.deltaY
        applyTransform()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            ? .copy
            : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty
        else { return false }
        onOpenURLs?(urls)
        return true
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas {
            panOffset.x += event.scrollingDeltaX
            panOffset.y -= event.scrollingDeltaY
            applyTransform()
            return
        }
        let delta = event.deltaY > 0 ? 1.1 : 1 / 1.1
        let loc = convert(event.locationInWindow, from: nil)
        zoom(by: delta, anchor: loc)
    }

    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        zoom(by: 1 + event.magnification, anchor: loc)
    }

    override func smartMagnify(with event: NSEvent) {
        if let videoView {
            videoView.smartMagnify(with: event)
            return
        }
        guard session.displayedImage != nil else { return }
        if userScale == nil {
            actualSize(nil)
        } else {
            zoomToFit(nil)
        }
    }

    private func zoom(by factor: CGFloat, anchor: CGPoint) {
        guard session.displayedImage != nil else { return }
        let backing = backingScaleForLayout()
        let imgPt = imageSizePoints(backing: backing)
        let oldScale = effectiveScale()
        let newScale = max(0.05, min(oldScale * factor, 32))
        guard abs(newScale - oldScale) > 0.0001 else { return }
        let mid = CGPoint(x: bounds.midX, y: bounds.midY)
        panOffset = ViewerGeometry.panOffset(
            afterZoomFrom: oldScale,
            to: newScale,
            imageSizePoints: imgPt,
            boundsMid: mid,
            currentPan: panOffset,
            anchor: anchor
        )
        userScale = newScale
        applyTransform()
    }

    private func defaultZoomAnchor() -> CGPoint {
        if let window {
            let loc = window.mouseLocationOutsideOfEventStream
            let inView = convert(loc, from: nil)
            if bounds.contains(inView) { return inView }
        }
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Laid out from the file's pixel size, so a display-size bitmap and the full one occupy the same frame.
    private func imageSizePoints(backing: CGFloat) -> CGSize {
        guard let image = session.displayedImage else { return .zero }
        if case .svg(let svg) = image.content {
            return CGSize(width: svg.size.width / backing, height: svg.size.height / backing)
        }
        return ViewerGeometry.imageSizeInPoints(
            pixelWidth: image.sourcePixelWidth,
            pixelHeight: image.sourcePixelHeight,
            backingScale: backing
        )
    }

    func stopVideo() {
        guard let videoView else { return }
        videoVolume = videoView.player.volume
        videoMuted = videoView.player.isMuted
        // The instantaneous rate drops to zero on pause and at the end of a clip.
        videoPlaybackRate = videoView.player.defaultRate
        videoView.removeFromSuperview()
        self.videoView = nil
    }

    private func showVideo(_ url: URL) {
        guard videoView == nil else { return }
        removeTiles()
        imageLayer.contents = nil
        imageLayerURL = nil
        toolTip = nil
        let video = VideoView(url: url, frame: bounds, preferences: session.preferences)
        videoView = video
        video.player.volume = videoVolume
        video.player.isMuted = videoMuted
        if videoPlaybackRate != 1 { video.player.defaultRate = videoPlaybackRate }
        video.onReady = { [weak self] in
            guard let self else { return }
            self.emitTTFPMarkerIfNeeded()
            NotificationCenter.default.post(name: .viewerDidDisplay, object: url)
            self.session.notifyDisplayedForPrefetch()
        }
        video.onError = { [weak self] message in
            self?.session.reportDecodeError(message, for: url)
        }
        video.onPlayNext = { [weak self, weak video] in
            self?.session.playNextVideo { video?.awaitingNextVideo == true }
        }
        video.canSwitchVideo = { [weak self] in
            self?.session.folderIndex?.adjacentVideoIndex(.next) != nil
        }
        video.onSwitchVideo = { [weak self] direction in
            self?.session.switchVideo(direction)
        }
        addSubview(video, positioned: .below, relativeTo: noticeLabel)
        video.start(paused: videoPausedWhileBrowsing)
    }

    private func redraw() {
        if session.currentURL != shownURL {
            shownURL = session.currentURL
            userScale = nil
            panOffset = .zero
            stopAnimation()
        }
        updateNotice()
        if let message = session.errorMessage {
            stopAnimation()
            removeTiles()
            imageLayer.contents = nil
            stopVideo()
            toolTip = message
        } else if session.isVideo, let url = session.currentURL {
            showVideo(url)
        } else if let image = session.displayedImage {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            show(image)
            applyTransform()
            CATransaction.commit()
            toolTip = nil
            NotificationCenter.default.post(name: .viewerDidDisplay, object: session.currentURL)
            session.notifyDisplayedForPrefetch()
            emitTTFPMarkerIfNeeded()
        } else if session.currentURL == nil {
            stopAnimation()
            removeTiles()
            imageLayer.contents = nil
            imageLayerURL = nil
            toolTip = nil
        }
        needsDisplay = true
    }

    private func show(_ image: DecodedImage) {
        guard case .bitmap(let cg) = image.content else {
            removeTiles()
            imageLayer.contents = nil
            imageLayerURL = nil
            return
        }
        let url = session.currentURL
        if ImageTiledLayer.isNeeded(width: cg.width, height: cg.height) {
            // A display-size bitmap of the same file stays underneath until the tiles are drawn.
            if imageLayerURL != url { imageLayer.contents = nil }
            let tiles = tiledLayer ?? makeTiledLayer()
            tiles.setImage(cg)
            return
        }
        removeTiles()
        imageLayerURL = url
        if let url, url.pathExtension.lowercased() == "gif" {
            if gifURL == url { return }
            if let frame = gifPlayer.loadFirstFrame(url: url) {
                gifURL = url
                imageLayer.contents = frame
                gifPlayer.attach(to: imageLayer)
                gifPlayer.start()
                return
            }
        }
        imageLayer.contents = cg
    }

    private func makeTiledLayer() -> ImageTiledLayer {
        let tiles = ImageTiledLayer()
        layer?.addSublayer(tiles)
        tiledLayer = tiles
        return tiles
    }

    private func removeTiles() {
        tiledLayer?.removeFromSuperlayer()
        tiledLayer = nil
    }

    private func stopAnimation() {
        gifPlayer.stop()
        gifURL = nil
    }

    private func observeOcclusion() {
        if let occlusionToken {
            NotificationCenter.default.removeObserver(occlusionToken)
            self.occlusionToken = nil
        }
        guard let window else { return }
        occlusionToken = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let window = self.window else { return }
                if window.occlusionState.contains(.visible) {
                    self.gifPlayer.start()
                } else {
                    self.gifPlayer.pause()
                }
            }
        }
    }

    private func updateNotice() {
        guard let message = session.noticeMessage else {
            noticeLabel?.removeFromSuperview()
            noticeLabel = nil
            return
        }
        if let noticeLabel {
            noticeLabel.stringValue = message
            return
        }
        // Keep text layout and constraints off the normal photo and movie launch path.
        let noticeLabel = NSTextField(wrappingLabelWithString: message)
        self.noticeLabel = noticeLabel
        noticeLabel.alignment = .center
        noticeLabel.font = .systemFont(ofSize: 12)
        noticeLabel.textColor = .secondaryLabelColor
        noticeLabel.drawsBackground = true
        noticeLabel.backgroundColor = .windowBackgroundColor
        noticeLabel.wantsLayer = true
        noticeLabel.layer?.zPosition = 1
        noticeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(noticeLabel)
        NSLayoutConstraint.activate([
            noticeLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            noticeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            noticeLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            noticeLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -24),
        ])
    }

    private func effectiveScale() -> CGFloat {
        guard session.displayedImage != nil else { return 1 }
        let imgPt = imageSizePoints(backing: backingScaleForLayout())
        let base = ViewerGeometry.initialScale(imageSizePoints: imgPt, viewportSizePoints: bounds.size).scale
        return userScale ?? base
    }

    private func applyTransform() {
        guard session.displayedImage != nil else {
            imageLayer.frame = bounds
            return
        }
        let backing = backingScaleForLayout()
        let imgPt = imageSizePoints(backing: backing)
        let scale = effectiveScale()
        imageLayer.contentsScale = backing
        let w = imgPt.width * scale
        let h = imgPt.height * scale
        var frame = CGRect(
            x: bounds.midX - w / 2 + panOffset.x,
            y: bounds.midY - h / 2 + panOffset.y,
            width: w,
            height: h
        )
        frame = clamp(frame: frame, in: bounds)
        if case .svg = session.displayedImage?.content {
            svgFrame = frame
            needsDisplay = true
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = frame
        tiledLayer?.contentsScale = backing
        tiledLayer?.frame = frame
        CATransaction.commit()
    }

    private func clamp(frame: CGRect, in bounds: CGRect) -> CGRect {
        var f = frame
        if f.width <= bounds.width {
            f.origin.x = bounds.midX - f.width / 2
        } else {
            if f.minX > bounds.minX { f.origin.x = bounds.minX }
            if f.maxX < bounds.maxX { f.origin.x = bounds.maxX - f.width }
        }
        if f.height <= bounds.height {
            f.origin.y = bounds.midY - f.height / 2
        } else {
            if f.minY > bounds.minY { f.origin.y = bounds.minY }
            if f.maxY < bounds.maxY { f.origin.y = bounds.maxY - f.height }
        }
        return f
    }

    private func backingScaleForLayout() -> CGFloat {
        ViewerGeometry.effectiveBackingScale(window: window)
    }

    private func emitTTFPMarkerIfNeeded() {
        #if JUSTVIEW_BENCHMARK
        let emit = true
        #else
        let emit = ProcessInfo.processInfo.environment["JUSTVIEW_TTFP_MARKER"] == "1"
        #endif
        guard emit, let url = session.currentURL else { return }
        let ms = (CFAbsoluteTimeGetCurrent() - LaunchTimestamp.processStart) * 1000
        fputs("justView.didDisplay \(String(format: "%.2f", ms))\t\(url.path)\n", stderr)
        fflush(stderr)
        #if JUSTVIEW_BENCHMARK
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            NSApp.terminate(nil)
        }
        #else
        if ProcessInfo.processInfo.environment["JUSTVIEW_TTFP_MARKER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if case .svg(let svg) = session.displayedImage?.content {
            // Draw into the clipped viewport even when the canvas is much larger.
            svg.draw(in: svgFrame)
            return
        }
        if session.errorMessage == nil, session.currentURL == nil {
            let hint = "Drop an image or video here, press ⌘O, or open a file from Finder."
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: {
                    let p = NSMutableParagraphStyle()
                    p.alignment = .center
                    return p
                }(),
            ]
            let s = hint as NSString
            let maxWidth = min(bounds.width - 48, 400)
            let rect = CGRect(x: bounds.midX - maxWidth / 2, y: bounds.midY - 20, width: maxWidth, height: 40)
            s.draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attrs)
        }
        if let message = session.errorMessage {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: {
                    let p = NSMutableParagraphStyle()
                    p.alignment = .center
                    p.lineBreakMode = .byWordWrapping
                    return p
                }(),
            ]
            let title = session.isVideo ? "Cannot play this video\n" : "Cannot display this image\n"
            let body = title + message
            let maxWidth = min(bounds.width - 48, 420)
            let rect = CGRect(x: bounds.midX - maxWidth / 2, y: bounds.midY - 40, width: maxWidth, height: 80)
            (body as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
        }
    }
}
