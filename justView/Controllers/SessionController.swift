import AppKit
import Foundation

enum DecodeStage {
    case display
    case full
}

@MainActor
final class SessionController: NSObject {
    static let manualNavigationKey = "manualNavigation"
    private(set) var currentURL: URL? {
        didSet { isVideo = currentURL.map(SupportedTypeRegistry.isVideo) ?? false }
    }
    private(set) var isVideo = false
    private(set) var folderIndex: FolderIndex?
    private var folderURLs: [URL] = []
    private var folderSortOrder: NameSortOrder = .finder
    private var openedVideo = false
    private var listingGeneration = 0
    var onFolderIndexChanged: (() -> Void)?
    private(set) var displayedImage: DecodedImage?
    private(set) var errorMessage: String?
    /// Shown over the photo; unlike `errorMessage` it never hides it.
    private(set) var noticeMessage: String?
    private(set) var lastNavigationOffset: Int = 1

    private var cache: ImageCache
    private lazy var scheduler: LoadScheduler = LoadScheduler(cache: cache, session: self)
    private(set) var preferences: Preferences
    private var pendingVideoAdvance: (() -> Bool)?
    private var prefetchScheduledForCurrent = false

    /// Backing pixels for display-size decode (window × scale).
    var viewportMaxDisplayPixels: () -> Int = { 4096 }

    init(preferences: Preferences = Preferences()) {
        cache = ImageCache(byteLimit: preferences.preloadingMode.cacheByteLimit)
        self.preferences = preferences
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(browsingModeChanged(_:)),
                                               name: .folderBrowsingModeChanged, object: nil)
    }

    func preferencesDidChange(_ preferences: Preferences) {
        self.preferences = preferences
        reconfigureCacheIfNeeded(preferences: preferences)
        resortIfNeeded(preferences: preferences)
        if currentURL != nil {
            prefetchScheduledForCurrent = false
            loadCurrent()
        }
    }

    func open(url: URL, preferences: Preferences, batchURLs: [URL] = []) {
        self.preferences = preferences
        reconfigureCacheIfNeeded(preferences: preferences)
        folderIndex = nil
        folderURLs = []
        currentURL = url
        openedVideo = isVideo
        errorMessage = nil
        noticeMessage = nil
        displayedImage = nil
        prefetchScheduledForCurrent = false
        lastNavigationOffset = 1
        notifyURLChanged()
        loadCurrent()
        buildIndexAsync(for: url, preferences: preferences, batchURLs: batchURLs)
    }

    func goNext() { navigate(offset: 1) }

    func goPrevious() { navigate(offset: -1) }

    func switchVideo(_ direction: VideoDirection) {
        guard isVideo, let index = folderIndex,
              let destination = index.adjacentVideoIndex(direction) else { return }
        navigate(offset: destination - index.currentIndex)
    }

    func playNextVideo(if stillEnded: @escaping () -> Bool) {
        guard isVideo, preferences.videoEndMode == .next, stillEnded() else { return }
        // A short clip can finish before the background directory listing.
        guard let index = folderIndex else {
            pendingVideoAdvance = stillEnded
            return
        }
        guard let next = index.nextVideoIndex else { return }
        navigate(offset: next - index.currentIndex, manual: false)
    }

    func resortIfNeeded(preferences: Preferences) {
        guard folderIndex != nil, folderSortOrder != preferences.nameSortOrder else { return }
        refilterFolder()
        onFolderIndexChanged?()
    }

    @objc private func browsingModeChanged(_ notification: Notification) {
        guard notification.object as? Preferences === preferences, folderIndex != nil else { return }
        refilterFolder()
        if prefetchScheduledForCurrent { schedulePrefetch(preferences: preferences) }
        onFolderIndexChanged?()
    }

    private func refilterFolder() {
        guard let url = currentURL?.standardizedFileURL, let position = folderURLs.firstIndex(of: url) else { return }
        var index = FolderIndex(urls: folderURLs, currentIndex: position)
        if folderSortOrder != preferences.nameSortOrder {
            folderSortOrder = preferences.nameSortOrder
            index = index.resort(sortOrder: folderSortOrder)
            folderURLs = index.urls
        }
        folderIndex = index.filtered(by: preferences.folderBrowsingMode, openedVideo: openedVideo)
    }

    func applyDecoded(_ image: DecodedImage, for url: URL, stage: DecodeStage) {
        guard url == currentURL else { return }
        // Never replace a bitmap with a smaller one (late display decode after the full one).
        if let cur = displayedImage, stage == .display, cur.pixelWidth >= image.pixelWidth { return }
        displayedImage = image
        errorMessage = nil
        NotificationCenter.default.post(name: .sessionDidUpdateDisplay, object: self)
    }

    func reportDecodeError(_ message: String, for url: URL) {
        guard url == currentURL else { return }
        errorMessage = message
        displayedImage = nil
        NotificationCenter.default.post(name: .sessionDidUpdateDisplay, object: self)
    }

    func notifyDisplayedForPrefetch() {
        guard !prefetchScheduledForCurrent else { return }
        prefetchScheduledForCurrent = true
        schedulePrefetch(preferences: preferences)
    }

    /// Image Info panel is meaningful only when a file loaded without a blocking error.
    func canShowInfoPanel() -> Bool {
        currentURL != nil && errorMessage == nil
    }

    func canMoveCurrentToTrash() -> Bool {
        currentURL != nil && errorMessage == nil
    }

    /// Moves the current file to the system Trash with no confirmation; shows the next image or empty state.
    func moveCurrentFileToTrash() {
        guard canMoveCurrentToTrash(), let url = currentURL else { return }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            reportDecodeError("Could not move to Trash: \(error.localizedDescription)", for: url)
            return
        }
        cache.remove(for: url)
        prefetchScheduledForCurrent = false
        InfoPanelController.existing?.closePanel()

        let std = url.standardizedFileURL
        folderURLs.removeAll { $0 == std }
        if let index = folderIndex, let idx = index.urls.firstIndex(where: { $0.standardizedFileURL == std }) {
            if let nextIndex = index.removingEntry(at: idx) {
                folderIndex = nextIndex
                guard let nextURL = nextIndex.currentURL else { return }
                switchTo(url: nextURL)
            } else {
                folderIndex = nil
                scheduler.abandonCurrentFile()
                clearAfterLastFileRemoved()
            }
            return
        }

        scheduler.abandonCurrentFile()
        clearAfterLastFileRemoved()
    }

    func leaveForAudio() {
        guard currentURL != nil else { return }
        listingGeneration &+= 1
        pendingVideoAdvance = nil
        folderIndex = nil
        scheduler.abandonCurrentFile()
        clearAfterLastFileRemoved()
    }

    private func clearAfterLastFileRemoved() {
        folderURLs = []
        currentURL = nil
        displayedImage = nil
        errorMessage = nil
        noticeMessage = nil
        notifyURLChanged()
        notifyDisplay()
    }

    /// Best available bitmap for printing (prefers full-resolution cache).
    func printableImage() -> DecodedImage? {
        guard !isVideo, errorMessage == nil, let url = currentURL else { return nil }
        if let displayedImage, displayedImage.isFullResolution { return displayedImage }
        if let best = cache.bestImage(for: url, preferFull: true) { return best }
        return displayedImage
    }

    private func navigate(offset: Int, manual: Bool = true) {
        lastNavigationOffset = offset
        prefetchScheduledForCurrent = false

        if let index = folderIndex {
            guard let newIdx = index.index(at: offset), newIdx != index.currentIndex else { return }
            folderIndex = index.withCurrentIndex(newIdx)
            guard let url = folderIndex?.currentURL else { return }
            switchTo(url: url, manual: manual)
            return
        }

        if let url = currentURL {
            buildIndexAsync(for: url, preferences: preferences, batchURLs: [])
        }
    }

    private func switchTo(url: URL, manual: Bool = false) {
        currentURL = url
        errorMessage = nil
        displayedImage = isVideo ? nil : cache.bestImage(for: url, preferFull: true)
        notifyURLChanged(manual: manual)
        loadCurrent()
        if !isVideo { notifyDisplayedForPrefetch() }
    }

    private func notifyURLChanged(manual: Bool = false) {
        pendingVideoAdvance = nil
        NotificationCenter.default.post(name: .sessionDidChangeCurrentURL, object: self,
                                        userInfo: manual ? [Self.manualNavigationKey: true] : nil)
    }

    private func buildIndexAsync(for url: URL, preferences: Preferences, batchURLs: [URL]) {
        listingGeneration &+= 1
        let generation = listingGeneration
        let sortOrder = preferences.nameSortOrder
        let mode = preferences.folderBrowsingMode
        let initialVideo = openedVideo
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                var index = try FolderIndex.build(openedFile: url, sortOrder: sortOrder)
                if !batchURLs.isEmpty {
                    index = FolderIndex.merging(
                        batch: batchURLs,
                        into: index,
                        openedFile: url,
                        sortOrder: sortOrder
                    )
                }
                let completeURLs = index.urls
                let filtered = index.filtered(by: mode, openedVideo: initialVideo)
                DispatchQueue.main.async {
                    guard let self, self.currentURL == url, self.listingGeneration == generation else { return }
                    self.folderURLs = completeURLs
                    self.folderSortOrder = sortOrder
                    self.folderIndex = filtered
                    if self.preferences.folderBrowsingMode != mode || self.preferences.nameSortOrder != sortOrder {
                        self.refilterFolder()
                    }
                    self.onFolderIndexChanged?()
                    if let ended = self.pendingVideoAdvance {
                        self.pendingVideoAdvance = nil
                        self.playNextVideo(if: ended)
                    } else if self.prefetchScheduledForCurrent {
                        self.schedulePrefetch(preferences: self.preferences)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.listingGeneration == generation else { return }
                    self.folderListingFailed(for: url)
                }
            }
        }
    }

    /// macOS refused (or failed) to list the folder: keep showing the opened file alone.
    func folderListingFailed(for url: URL) {
        guard currentURL == url else { return }
        listingGeneration &+= 1
        folderURLs = []
        pendingVideoAdvance = nil
        folderIndex = FolderIndex(urls: [url], currentIndex: 0)
        noticeMessage = "Cannot list this folder, so only this file is shown. "
            + "To use ← and →, allow access in System Settings → Privacy & Security → Files and Folders."
        notifyDisplay()
    }

    private func loadCurrent() {
        guard let url = currentURL else { return }
        if isVideo {
            scheduler.abandonCurrentFile()
            return
        }
        let maxPx = viewportMaxDisplayPixels()
        scheduler.makeCurrent(url)
        if let img = cache.bestImage(for: url, preferFull: true) {
            displayedImage = img
            notifyDisplay()
            if !img.isFullResolution, needsFullDecode(display: img) {
                scheduler.scheduleFullUpgrade(url: url)
            }
            return
        }
        scheduler.scheduleCurrent(url: url, maxDisplayPixels: maxPx, upgradeToFull: true)
    }

    private func notifyDisplay() {
        NotificationCenter.default.post(name: .sessionDidUpdateDisplay, object: self)
    }

    private func schedulePrefetch(preferences: Preferences) {
        let mode = preferences.preloadingMode
        guard mode != .disabled, let index = folderIndex else { return }
        let neighbors = index.photoNeighbors(radius: mode.neighborRadius, direction: lastNavigationOffset)
        scheduler.prefetch(
            urls: neighbors,
            maxDisplayPixels: viewportMaxDisplayPixels(),
            fullResURL: index.url(offset: lastNavigationOffset).flatMap { neighbors.contains($0) ? $0 : nil },
            byteLimit: mode.cacheByteLimit
        )
    }

    private func needsFullDecode(display: DecodedImage) -> Bool {
        !display.isDisplayAlreadyAtSourceResolution
    }

    private func reconfigureCacheIfNeeded(preferences: Preferences) {
        let limit = preferences.preloadingMode.cacheByteLimit
        if cache.byteLimit != limit {
            cache.setByteLimit(limit)
        }
    }
}
