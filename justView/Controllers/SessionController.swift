import AppKit
import Foundation

enum DecodeStage {
    case display
    case full
}

@MainActor
final class SessionController: NSObject {
    private(set) var currentURL: URL?
    private(set) var folderIndex: FolderIndex?
    private(set) var displayedImage: DecodedImage?
    private(set) var errorMessage: String?
    /// Shown over the photo; unlike `errorMessage` it never hides it.
    private(set) var noticeMessage: String?
    private(set) var lastNavigationOffset: Int = 1

    private var cache: ImageCache
    private lazy var scheduler: LoadScheduler = LoadScheduler(cache: cache, session: self)
    private var preferencesRef: Preferences?
    private var prefetchScheduledForCurrent = false
    private var pendingBatchURLs: [URL] = []

    /// Backing pixels for display-size decode (window × scale).
    var viewportMaxDisplayPixels: () -> Int = { 4096 }

    init(preferences: Preferences = Preferences()) {
        cache = ImageCache(byteLimit: preferences.preloadingMode.cacheByteLimit)
        super.init()
        preferencesRef = preferences
    }

    func preferencesDidChange(_ preferences: Preferences) {
        preferencesRef = preferences
        reconfigureCacheIfNeeded(preferences: preferences)
        resortIfNeeded(preferences: preferences)
        if currentURL != nil {
            prefetchScheduledForCurrent = false
            loadCurrent()
        }
    }

    func open(url: URL, preferences: Preferences, batchURLs: [URL] = []) {
        preferencesRef = preferences
        reconfigureCacheIfNeeded(preferences: preferences)
        currentURL = url
        errorMessage = nil
        noticeMessage = nil
        displayedImage = nil
        prefetchScheduledForCurrent = false
        pendingBatchURLs = batchURLs
        lastNavigationOffset = 1
        notifyURLChanged()
        let batch = pendingBatchURLs
        buildIndexAsync(for: url, preferences: preferences, batchURLs: batch)
        loadCurrent()
    }

    func goNext() { navigate(offset: 1) }

    func goPrevious() { navigate(offset: -1) }

    func resortIfNeeded(preferences: Preferences) {
        guard var index = folderIndex else { return }
        folderIndex = index.resort(sortOrder: preferences.nameSortOrder)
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
        guard let prefs = preferencesRef, !prefetchScheduledForCurrent else { return }
        prefetchScheduledForCurrent = true
        schedulePrefetch(preferences: prefs)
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
        InfoPanelController.shared.closePanel()

        let std = url.standardizedFileURL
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

    private func clearAfterLastFileRemoved() {
        currentURL = nil
        displayedImage = nil
        errorMessage = nil
        noticeMessage = nil
        notifyURLChanged()
        notifyDisplay()
    }

    /// Best available bitmap for printing (prefers full-resolution cache).
    func printableImage() -> DecodedImage? {
        guard errorMessage == nil, let url = currentURL else { return nil }
        if let displayedImage, displayedImage.isFullResolution { return displayedImage }
        if let best = cache.bestImage(for: url, preferFull: true) { return best }
        return displayedImage
    }

    private func navigate(offset: Int) {
        lastNavigationOffset = offset
        prefetchScheduledForCurrent = false

        if let index = folderIndex {
            guard let newIdx = index.index(at: offset) else { return }
            folderIndex = index.withCurrentIndex(newIdx)
            guard let url = folderIndex?.currentURL else { return }
            switchTo(url: url)
            return
        }

        if let url = currentURL, let prefs = preferencesRef {
            buildIndexAsync(for: url, preferences: prefs, batchURLs: [])
        }
    }

    private func switchTo(url: URL) {
        currentURL = url
        errorMessage = nil
        displayedImage = cache.bestImage(for: url, preferFull: true)
        notifyURLChanged()
        loadCurrent()
        if let prefs = preferencesRef { schedulePrefetch(preferences: prefs) }
    }

    private func notifyURLChanged() {
        NotificationCenter.default.post(name: .sessionDidChangeCurrentURL, object: self)
    }

    private func buildIndexAsync(for url: URL, preferences: Preferences, batchURLs: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                var index = try FolderIndex.build(openedFile: url, sortOrder: preferences.nameSortOrder)
                if !batchURLs.isEmpty {
                    index = FolderIndex.merging(
                        batch: batchURLs,
                        into: index,
                        openedFile: url,
                        sortOrder: preferences.nameSortOrder
                    )
                }
                DispatchQueue.main.async {
                    guard let self, self.currentURL == url else { return }
                    self.pendingBatchURLs = []
                    self.folderIndex = index
                }
            } catch {
                DispatchQueue.main.async {
                    self?.folderListingFailed(for: url)
                }
            }
        }
    }

    /// macOS refused (or failed) to list the folder: keep showing the opened file alone.
    func folderListingFailed(for url: URL) {
        guard currentURL == url else { return }
        folderIndex = FolderIndex(urls: [url], currentIndex: 0)
        noticeMessage = "Cannot list this folder, so only this file is shown. "
            + "To use ← and →, allow access in System Settings → Privacy & Security → Files and Folders."
        notifyDisplay()
    }

    private func loadCurrent() {
        guard let url = currentURL else { return }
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
        let radius = mode.neighborRadius
        var neighbors: [URL] = []
        for delta in -radius ... radius where delta != 0 {
            if let u = index.url(offset: delta) { neighbors.append(u) }
        }
        let sorted = neighbors.sorted { a, b in
            let dir = lastNavigationOffset
            let ad = index.urls.firstIndex(of: a).map { $0 - index.currentIndex } ?? 0
            let bd = index.urls.firstIndex(of: b).map { $0 - index.currentIndex } ?? 0
            if dir >= 0 { return ad < bd }
            return ad > bd
        }
        let fullNeighbor = index.url(offset: lastNavigationOffset)
        scheduler.prefetch(
            urls: sorted,
            maxDisplayPixels: viewportMaxDisplayPixels(),
            fullResURL: fullNeighbor,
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