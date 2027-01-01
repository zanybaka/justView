import AppKit

@MainActor
private final class TrackCell: NSTableCellView {
    let name = audioLabel(14, .medium)
    let detail = audioLabel(12)
    let time = audioLabel(12)
    let state = NSImageView()
    let heart = AudioButton("heart", "Add to Favourites", 16)
    private var isHovered = false
    private var tracking: NSTrackingArea?
    var active = false { didSet { updateHighlight() } }
    var minimal = false
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        super.updateTrackingAreas()
        let next = NSTrackingArea(
            rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(next)
        tracking = next
        if let window {
            isHovered = visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
        updateHighlight()
    }
    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateHighlight()
    }
    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateHighlight()
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    private func updateHighlight() {
        let tint: NSColor = active ? (minimal ? .controlAccentColor : .white) : .labelColor
        let strength: CGFloat = active ? (isHovered ? 0.25 : 0.15) : (isHovered ? 0.09 : 0)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = tint.withAlphaComponent(strength).cgColor
        }
    }
    let action = AudioButton("eye.slash", "Hide", 15)
    let trash = AudioButton("trash", "Move to Trash…", 15)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        time.alignment = .right
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        time.textColor = .secondaryLabelColor
        trash.hoverTint = .systemRed
        [name, detail, state, time, heart, action, trash].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let w = bounds.width
        let y = bounds.midY
        let x = w - (trash.isHidden ? 36 : 68)
        let right = x - (heart.isHidden || action.isHidden ? 0 : 32)
        heart.frame = NSRect(x: right, y: y - 15, width: 30, height: 30)
        state.frame = NSRect(x: 8, y: y - 14, width: 28, height: 28)
        name.frame = NSRect(x: 44, y: y, width: max(0, right - 110), height: 19)
        detail.frame = NSRect(x: 44, y: y - 18, width: max(0, right - 110), height: 17)
        time.frame = NSRect(x: right - 63, y: y - 8, width: 60, height: 16)
        action.frame = NSRect(x: x, y: y - 15, width: 30, height: 30)
        trash.frame = NSRect(x: x + 32, y: y - 15, width: 30, height: 30)
    }
}

@MainActor
final class AudioList: NSView, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate {
    override var isFlipped: Bool { true }
    let playback: AudioPlayback
    private let title = audioLabel(19, .semibold)
    private let subtitle = audioLabel(12)
    private let search = NSSearchField()
    private let find = AudioButton("magnifyingglass", "Find a track")
    let collapse = AudioButton("xmark", "Hide list", 14)
    private let start = AudioTextButton("play.fill", "Play from start", 12, text: "From start")
    private let hiddenButton = AudioTextButton("eye.slash", "Hidden", 14, text: "Hidden")
    private let undo = AudioButton("arrow.uturn.backward", "Undo list edit")
    private let scroll = NSScrollView()
    let table = NSTableView()
    private(set) var rows: [Int] = []
    private var metadata: [Int: AudioTags] = [:]
    private var lookup: Task<Void, Never>?
    private var showingHidden = false
    private var prior: Int?
    private var animateEdit = false
    private var cursor: Int?
    private var minimal = false
    private var rowNames: [String] = []
    private var positions: [Int: Int] = [:]
    var message: ((String) -> Void)?
    var onOpen: (() -> Void)?
    var onSourceReturn: (() -> Void)?
    var searching: Bool { !search.isHidden }

    init(_ playback: AudioPlayback) {
        self.playback = playback
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 22
        layer?.borderWidth = 1
        layer?.masksToBounds = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let column = NSTableColumn(identifier: .init("track"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 3)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.target = self
        table.action = #selector(clicked)
        table.delegate = self
        table.dataSource = self
        scroll.documentView = table
        search.placeholderString = "Track or artist"
        search.delegate = self
        search.isHidden = true
        subtitle.textColor = .secondaryLabelColor
        [scroll, title, subtitle, find, collapse, search, start, hiddenButton, undo].forEach(addSubview)
        find.handler = { [weak self] in self?.toggleSearch() }
        start.handler = { [weak self] in
            guard let self, let id = self.playback.queue?.visible.first else { return }
            self.playback.select(id)
        }
        undo.handler = { [weak self] in
            self?.showingHidden = false
            self?.playback.edit { $0.undo() }
        }
        hiddenButton.handler = { [weak self] in
            guard let self, let queue = self.playback.queue else { return }
            if queue.showingFavourites {
                self.onSourceReturn?()
            } else if queue.isPlaylist && queue.restorable.isEmpty {
                self.onOpen?()
            } else {
                self.showingHidden.toggle()
                self.search.stringValue = ""
                self.refresh(center: true)
            }
        }
        applyStyle(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func applyStyle(_ minimal: Bool) {
        self.minimal = minimal
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor =
                (minimal
                ? NSColor.controlBackgroundColor
                : NSColor(srgbRed: 0.039, green: 0.099, blue: 0.16, alpha: 0.74)).cgColor
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.13).cgColor
        }
        updateVisibleCells()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyStyle(minimal)
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        title.frame = CGRect(x: 20, y: 17, width: w - 113, height: 25)
        subtitle.frame = CGRect(x: 20, y: 45, width: w - 40, height: 18)
        collapse.frame = CGRect(x: w - 47, y: 21, width: 32, height: 32)
        find.frame = CGRect(x: w - 84, y: 21, width: 32, height: 32)
        search.frame = CGRect(x: 17, y: 68, width: w - 34, height: 25)
        let y: CGFloat = searching ? 102 : 71
        scroll.frame = CGRect(x: 10, y: y, width: w - 20, height: max(0, h - y - 54))
        let height: CGFloat = h >= 740 ? 65 : h >= 590 ? 56 : 50
        if table.rowHeight != height { table.rowHeight = height }
        table.tableColumns.first?.width = scroll.contentSize.width
        start.frame = CGRect(x: 12, y: h - 45, width: 106, height: 32)
        hiddenButton.frame = CGRect(x: w / 2 - 49, y: h - 45, width: 124, height: 32)
        undo.frame = CGRect(x: w - 49, y: h - 45, width: 32, height: 32)
    }

    func reset() {
        lookup?.cancel()
        metadata.removeAll()
        rowNames = []
        showingHidden = false
        search.stringValue = ""
        search.isHidden = true
        prior = nil
        rows = []
        positions.removeAll()
        cursor = nil
        table.reloadData()
        needsLayout = true
    }

    func cachedTags(for id: Int?) -> AudioTags? { id.flatMap { metadata[$0] } }
    func load(_ source: AudioSource) {
        rowNames = source.urls.map { $0.deletingPathExtension().lastPathComponent }
        refresh(center: true)
        lookup = Task { [weak self] in
            for id in source.urls.indices {
                if Task.isCancelled { return }
                let info = await AudioTags.read(source.urls[id], artwork: false)
                guard !Task.isCancelled else { return }
                self?.metadata[id] = info
                if let self, let row = self.positions[id],
                    let cell = self.table.view(atColumn: 0, row: row, makeIfNecessary: false) as? TrackCell
                {
                    self.configure(cell, id)
                }
                if id % 32 == 31 { await Task.yield() }
            }
            if self?.search.stringValue.isEmpty == false { self?.refresh() }
        }
    }

    func toggleSearch() {
        search.isHidden.toggle()
        needsLayout = true
        search.stringValue = ""
        window?.makeFirstResponder(searching ? search : superview)
        refresh(center: true)
    }
    func controlTextDidChange(_ obj: Notification) { refresh() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.cancelOperation(_:)) {
            toggleSearch()
            return true
        }
        if command == #selector(NSResponder.insertNewline(_:)) {
            if let first = rows.first { activate(first) }
            return true
        }
        return false
    }

    func refresh(center: Bool = false) {
        let q = playback.loading ? nil : playback.queue
        if q?.showingFavourites == true || q?.restorable.isEmpty != false { showingHidden = false }
        let ids = showingHidden ? q?.restorable.sorted() ?? [] : q?.visible ?? []
        let query = search.stringValue
        let before = rows
        rows =
            query.isEmpty
            ? ids
            : ids.filter { id in
                let tags = metadata[id]
                return [q?.source.urls[id].lastPathComponent, tags?.title, tags?.artist].compactMap { $0 }
                    .joined(separator: " ").localizedCaseInsensitiveContains(query)
            }
        if before != rows { positions = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1, $0) }) }
        title.stringValue = showingHidden ? "Hidden" : q?.name ?? "Audio"
        title.toolTip = title.stringValue
        let slot = q?.current.flatMap { ids.firstIndex(of: $0) }
        let position = slot.map { "\($0+1) of \(ids.count)" } ?? "\(ids.count) tracks"
        subtitle.stringValue =
            (!query.isEmpty
                ? "\(rows.count) results"
                : showingHidden
                    ? (q?.source.playlist == true ? "Removed from this playlist" : "Hidden in this folder")
                    : (q?.isPlaylist == true ? "Playlist" : "Folder") + "   ·   " + position)
        let n = q?.restorable.count ?? 0
        let other =
            q?.showingFavourites == true
            ? "Back"
            : q?.isPlaylist == true
                ? (showingHidden ? "Show all" : n > 0 ? "Removed (\(n))" : "Open")
                : showingHidden ? "Show all" : "Hidden" + (n == 0 ? "" : " (\(n))")
        hiddenButton.title = "  " + other
        hiddenButton.symbol(
            q?.isPlaylist == true || showingHidden ? "list.bullet" : "eye.slash", other, 14)
        hiddenButton.isEnabled = q?.isPlaylist == true || n > 0
        start.isEnabled = q?.visible.isEmpty == false
        undo.isEnabled = q?.canUndo == true
        let moving = animateEdit && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        animateEdit = false
        if moving, before.count == rows.count + 1,
            let i = before.firstIndex(where: { positions[$0] == nil }),
            Array(before.prefix(i)) + Array(before.dropFirst(i + 1)) == rows
        {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.19
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                table.beginUpdates()
                table.removeRows(at: IndexSet(integer: i), withAnimation: [.slideUp, .effectFade])
                table.endUpdates()
            }
        } else if before != rows || center {
            table.reloadData()
        }
        if center || prior != q?.current {
            cursor = nil
            if !moving, let id = q?.current, let row = rows.firstIndex(of: id) {
                layoutSubtreeIfNeeded()
                let rect = table.rect(ofRow: row)
                if center || !scroll.contentView.bounds.contains(rect) {
                    let offset = max(
                        0,
                        min(
                            table.bounds.height - scroll.contentSize.height,
                            rect.midY - scroll.contentSize.height / 2))
                    scroll.contentView.scroll(to: .init(x: 0, y: offset))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
            }
        }
        prior = q?.current
        updateVisibleCells()
    }
    private func updateVisibleCells() {
        let range = table.rows(in: table.visibleRect)
        for i in range.location..<NSMaxRange(range) where rows.indices.contains(i) {
            if let cell = table.view(atColumn: 0, row: i, makeIfNecessary: false) as? TrackCell {
                configure(cell, rows[i])
            }
        }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let key = NSUserInterfaceItemIdentifier("audioTrack")
        let cell =
            tableView.makeView(withIdentifier: key, owner: nil) as? TrackCell ?? TrackCell(frame: .zero)
        cell.identifier = key
        if rows.indices.contains(row) { configure(cell, rows[row]) }
        return cell
    }
    private func configure(_ cell: TrackCell, _ id: Int) {
        guard let q = playback.queue, q.source.urls.indices.contains(id) else { return }
        let url = q.source.urls[id]
        let active = q.current == id
        let info = active && playback.visualReady ? playback.tags : metadata[id] ?? AudioTags()
        cell.name.stringValue =
            info.title
            ?? (rowNames.indices.contains(id)
                ? rowNames[id] : url.deletingPathExtension().lastPathComponent)
        cell.detail.stringValue =
            info.title == nil
            ? url.pathExtension.uppercased()
            : [info.artist, url.lastPathComponent].compactMap { $0 }.joined(separator: "  ·  ")
        cell.toolTip = url.lastPathComponent
        cell.time.stringValue = info.duration > 0 ? audioTime(info.duration) : ""
        cell.state.image = NSImage(
            systemSymbolName: active ? (playback.playing ? "waveform" : "play.fill") : "music.note",
            accessibilityDescription: active ? "Current" : "Track")
        cell.state.contentTintColor =
            active ? (minimal ? .controlAccentColor : .white) : .secondaryLabelColor
        cell.minimal = minimal
        cell.active = active
        cell.heart.isHidden = showingHidden
        cell.heart.setFavourite(q.isFavourite(id))
        cell.heart.handler = { [weak self] in self?.toggleFavourite(id) }
        cell.layer?.borderWidth = cursor == id ? 2 : 0
        cell.layer?.borderColor = NSColor.controlAccentColor.cgColor
        cell.trash.isHidden = q.isPlaylist || showingHidden
        cell.action.isHidden = q.showingFavourites
        if !q.showingFavourites {
            cell.action.symbol(
                showingHidden ? "eye" : q.isPlaylist ? "minus.circle" : "eye.slash",
                showingHidden ? "Restore" : q.isPlaylist ? "Remove from queue" : "Hide", 15)
        }
        cell.action.handler = { [weak self] in self?.dismissRow(id) }
        cell.trash.handler = { [weak self] in self?.confirmTrash(id, url) }
        cell.needsLayout = true
    }

    @objc private func clicked() {
        guard rows.indices.contains(table.clickedRow) else { return }
        activate(rows[table.clickedRow])
    }
    func moveCursor(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let old = (cursor ?? playback.queue?.current).flatMap { rows.firstIndex(of: $0) } ?? -1
        let pos = min(rows.count - 1, max(0, old + delta))
        cursor = rows[pos]
        table.scrollRowToVisible(pos)
        updateVisibleCells()
    }
    func activateCursor() { if let cursor, rows.contains(cursor) { activate(cursor) } }
    private func activate(_ id: Int) {
        if showingHidden { dismissRow(id) } else { playback.select(id) }
        window?.makeFirstResponder(superview)
    }
    func toggleFavourite(_ id: Int) {
        guard let q = playback.queue, q.visible.contains(id), !playback.loading else { return }
        animateEdit = q.showingFavourites
        playback.edit { $0.toggleFavourite(id) }
    }
    func dismissRow(_ id: Int) {
        guard rows.contains(id) else { return }
        let restore = showingHidden
        animateEdit = true
        playback.edit { if restore { $0.restore(id) } else { $0.dismiss(id) } }
        window?.makeFirstResponder(superview)
    }
    private func confirmTrash(_ id: Int, _ url: URL) {
        guard let window, let q = playback.queue, !q.isPlaylist, q.visible.contains(id),
            q.source.urls[id] == url
        else { return }
        let alert = NSAlert()
        alert.messageText = "Move “\(url.lastPathComponent)” to Trash?"
        alert.informativeText =
            "This moves the file out of its folder. Choose Hide to skip it without changing the file."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        let original = playback.player.currentItem
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn, let self,
                self.playback.player.currentItem === original,
                let queue = self.playback.queue, !queue.isPlaylist, queue.visible.contains(id),
                queue.source.urls[id] == url
            else { return }
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                self.animateEdit = true
                self.playback.edit { $0.dismiss(id, trashedFile: true) }
            } catch { self.message?(error.localizedDescription) }
        }
    }
}
