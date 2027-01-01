import AppKit

extension NSColor {
    var mediaHoverFill: NSColor { withAlphaComponent(0.19) }
}

/// Keep AppKit's knob, track, drag behavior and keyboard handling. The pointer
/// preview is drawn in the slider itself so it never becomes a hit target.
@MainActor
final class MediaSlider: NSSlider {
    // VideoControlBar already highlights the entire timeline, including the clock.
    var drawsHoverBackground = true
    private(set) var previewX: CGFloat? {
        didSet { if oldValue != previewX { needsDisplay = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .activeInActiveApp],
                owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isEnabled: Bool {
        didSet { if !isEnabled { previewX = nil } }
    }

    override func mouseEntered(with event: NSEvent) { preview(event) }
    override func mouseMoved(with event: NSEvent) { preview(event) }
    override func mouseExited(with event: NSEvent) { previewX = nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        previewX = nil
    }

    private func preview(_ event: NSEvent) {
        guard isEnabled else { return }
        let x = convert(event.locationInWindow, from: nil).x
        let knobWidth = (cell as? NSSliderCell)?.knobRect(flipped: isFlipped).width ?? 0
        let inset = max(4, knobWidth / 2)
        previewX = min(bounds.maxX - inset, max(bounds.minX + inset, x))
    }

    override func draw(_ dirtyRect: NSRect) {
        if drawsHoverBackground, previewX != nil {
            NSColor.labelColor.mediaHoverFill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.midY, yRadius: bounds.midY).fill()
        }
        super.draw(dirtyRect)
        guard let x = previewX, !isHighlighted else { return }
        let y = (cell as? NSSliderCell)?.barRect(flipped: isFlipped).midY ?? bounds.midY
        let marker = NSBezierPath(ovalIn: NSRect(x: x - 4, y: y - 4, width: 8, height: 8))
        NSColor.white.setFill()
        marker.fill()
        NSColor.black.withAlphaComponent(0.4).setStroke()
        marker.lineWidth = 1
        marker.stroke()
    }
}
