import QuartzCore

/// Draws images too large for one GPU texture (a side above 16384 px) tile by tile.
final class ImageTiledLayer: CATiledLayer, @unchecked Sendable {
    static let maxTextureSide = 16_384

    static func isNeeded(width: Int, height: Int) -> Bool {
        max(width, height) > maxTextureSide
    }

    private let lock = NSLock()
    private var image: CGImage?

    override class func fadeDuration() -> CFTimeInterval { 0 }

    override init() {
        super.init()
        tileSize = CGSize(width: 512, height: 512)
        needsDisplayOnBoundsChange = true
        actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
    }

    override init(layer: Any) {
        super.init(layer: layer)
        image = (layer as? ImageTiledLayer)?.currentImage
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setImage(_ newImage: CGImage) {
        lock.lock()
        let changed = image !== newImage
        image = newImage
        lock.unlock()
        if changed { setNeedsDisplay() }
    }

    private var currentImage: CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return image
    }

    /// Called on background threads, once per tile; the context is clipped to that tile.
    override func draw(in context: CGContext) {
        guard let image = currentImage else { return }
        context.draw(image, in: bounds)
    }
}
