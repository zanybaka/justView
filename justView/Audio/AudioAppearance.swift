import AppKit

enum AudioStyle: String, CaseIterable {
    case poster = "Poster"
    case minimal = "Minimal"
    case mountains = "Sunset"
    case grove = "Перелесок"
    var isLandscape: Bool { self == .mountains || self == .grove }
    static let key = "audioVisualStyle"
    static var saved: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .minimal
    }
}

/// Time advances only while the scene is visible and playing, independently
/// of seeks, playback rate or track boundaries.
struct GroveClock {
    private(set) var elapsed: Double = 0
    private(set) var nextTrain: Double
    init(firstTrain: Double = .random(in: 300...600)) { nextTrain = firstTrain }
    var train: Double? {
        let phase = (elapsed - nextTrain) / 22
        return (0...1).contains(phase) ? phase : nil
    }
    mutating func advance(_ dt: Double) {
        elapsed += dt
        if elapsed > nextTrain + 22 { nextTrain += .random(in: 300...600) }
    }
}

@MainActor
final class AudioCanvas: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }
    var style = AudioStyle.minimal { didSet { needsDisplay = true } }
    var cover: CGImage? { didSet { if cover !== oldValue { needsDisplay = true } } }
    var minimal: Bool { style == .minimal }
    var animated = false { didSet { needsDisplay = true } }
    var clock = GroveClock()
    private var energy: CGFloat = 0

    func advance(seconds: Double, bass: CGFloat) {
        guard animated, style.isLandscape else { return }
        clock.advance(seconds)
        energy += (bass - energy) * (1 - exp(-seconds / 0.32))
        setNeedsDisplay(CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 0.52))
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }
        if minimal {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
            return
        }
        if style == .grove {
            drawGrove(width: w, height: h)
        } else if style == .mountains {
            color(0xf8dfb8).setFill()
            bounds.fill()
            color(0xff714c).setFill()
            let size = min(w * 0.28, h * 0.43) * (animated ? 1 + energy * 0.045 : 1)
            NSBezierPath(ovalIn: CGRect(x: w * 0.51 - size / 2, y: h * 0.03, width: size, height: size))
                .fill()
            for (j, ink) in [0x749d98, 0x50898a, 0x375d60, 0x1e424d, 0x1b3c48, 0x0d2935, 0x091923]
                .enumerated()
            {
                let t = CGFloat(j)
                let path = NSBezierPath()
                path.move(to: .init(x: 0, y: h))
                for i in 0...650 {
                    let x = CGFloat(i) / 650
                    var y = 0.31 + 0.078 * t + 0.069 * sin(x * 10 + t * 1.17)
                    y += 0.041 * sin(x * 21 + 2 * t) + 0.014 * cos(x * 40 + t)
                    y += 0.007 * sin(x * 165) + 0.004 * cos(x * 823 + t)
                    path.line(to: .init(x: x * w, y: y * h))
                }
                path.line(to: .init(x: w, y: h))
                path.close()
                color(ink).setFill()
                path.fill()
            }
        } else if let cover {
            // Derive a restrained tint from the thumbnail without stretching a low-resolution logo.
            var rgb = [UInt8](repeating: 0, count: 4)
            let space = CGColorSpaceCreateDeviceRGB()
            rgb.withUnsafeMutableBytes { pixels in
                let context = CGContext(
                    data: pixels.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.interpolationQuality = .high
                context?.draw(cover, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            let tint = NSColor(
                srgbRed: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255,
                alpha: 1)
            (tint.blended(withFraction: 0.72, of: color(0x101c25)) ?? color(0x293d43)).setFill()
            bounds.fill()
        } else {
            color(0x202c38).setFill()
            bounds.fill()
        }
    }

    /// Quiet late-summer landscape. Keep the horizon above the title, even in a short window.
    private func drawGrove(width w: CGFloat, height h: CGFloat) {
        let horizon = min(h * 0.39, max(110, h - 338))
        let scale = min(horizon / 260, w / 820)
        func polygon(_ ink: Int, _ points: [(CGFloat, CGFloat)]) {
            let path = NSBezierPath()
            for (i, p) in points.enumerated() {
                let v = NSPoint(x: p.0, y: p.1)
                if i == 0 { path.move(to: v) } else { path.line(to: v) }
            }
            path.close()
            color(ink).setFill()
            path.fill()
        }
        func oval(_ ink: Int, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
            color(ink).setFill()
            NSBezierPath(ovalIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)).fill()
        }
        let y = horizon
        color(0xb9c9c4).setFill()
        bounds.fill()
        oval(0xf4e7c6, w * 0.398, y * 0.52, 25 * scale, 25 * scale)
        for (x, level, width) in [
            (0.23, 0.42, 0.08), (0.31, 0.45, 0.056), (0.45, 0.57, 0.088), (0.73, 0.3, 0.19),
        ] {
            let drift =
                animated
                ? ((x + 0.18 + clock.elapsed * (0.003 + level * 0.004)).truncatingRemainder(dividingBy: 1.28)
                    - 0.18) : x
            let left = w * drift
            let top = y * level
            let length = width * w
            // Three softly rounded lobes move across the sky. No ground shadow.
            oval(0xdce0ce, left + length * 0.47, top, length * 0.49, scale * 4)
            oval(0xdce0ce, left + length * 0.41, top - scale * 3, length * 0.22, scale * 7)
            oval(0xdce0ce, left + length * 0.65, top - scale * 2, length * 0.16, scale * 5)
        }
        polygon(
            0x91a69c, [(0, y * 0.65), (w * 0.23, y * 0.84), (w * 0.61, y * 0.68), (w, y * 0.8), (w, y), (0, y)])
        polygon(
            0x788e78, [(0, y * 0.84), (w * 0.36, y * 0.85), (w * 0.74, y * 0.75), (w, y * 0.9), (w, y), (0, y)])
        for i in 0...148 {
            let u = CGFloat(i) / 148
            let top = y * (0.84 + 0.025 * sin(u * 17) + 0.016 * cos(u * 34))
            let r = y * (0.025 + 0.013 * cos(u * 680))
            color(0x526e60).setFill()
            CGRect(x: w * u - w / 108, y: top, width: w / 54, height: y * 0.1).fill()
            oval(0x526e60, w * u, top, w / 108, r)
        }
        polygon(
            0x526e60,
            [(0, y * 0.86), (w * 0.28, y * 0.83), (w * 0.51, y * 0.85), (w, y * 0.81), (w, y), (0, y)])
        polygon(
            0xc3ac6e,
            [
                (0, y * 0.89), (w * 0.3, y * 0.91), (w * 0.55, y * 0.88), (w, y * 0.87), (w, y * 1.14),
                (0, y * 1.14),
            ])
        if animated, let progress = clock.train {
            let car = min(50 * scale, w * 0.05)
            let base = y * 0.887
            let front = (w + 5 * car) * progress
            for i in 1...5 {
                let x = front - CGFloat(i) * car
                color(0x38524c).setFill()
                CGRect(x: x, y: base - scale * 10, width: car - scale, height: scale * 10).fill()
                color(0xa8593b).setFill()
                CGRect(x: x, y: base - scale * 10, width: car - scale, height: scale * 2).fill()
                color(0xe4dab4).setFill()
                for j in 0..<7 {
                    CGRect(
                        x: x + car * (0.06 + CGFloat(j) * 0.13), y: base - scale * 6.8, width: car * 0.082,
                        height: scale * 3.1
                    ).fill()
                }
            }
        }
        for (u, s, roof) in [(0.331, 0.7, 0x394e47), (0.37, 1.0, 0x844c36), (0.409, 0.64, 0x384c46)] {
            let x = w * u
            let base = y * 0.906
            let a = s * scale
            polygon(0xb9aa86, [(x, base), (x, base - 9 * a), (x + 26 * a, base - 9 * a), (x + 26 * a, base)])
            polygon(
                roof,
                [
                    (x - 2 * a, base - 8 * a), (x + 4 * a, base - 16 * a), (x + 21 * a, base - 16 * a),
                    (x + 29 * a, base - 8 * a),
                ])
            polygon(
                0x46534a,
                [
                    (x, base), (x, base - 8 * a), (x + 4 * a, base - 14 * a), (x + 10 * a, base - 8 * a),
                    (x + 10 * a, base),
                ])
        }
        do {
            let bright = NSBezierPath()
            let dark = NSBezierPath()
            let count = min(1250, Int(w * 0.68))
            for i in 0..<count {
                let u = (CGFloat(i) * 0.61803398875).truncatingRemainder(dividingBy: 1)
                let x = u * w
                let field = u < 0.32 ? 0.95 + 0.07 * u / 0.32 : 1.02 - 0.12 * (u - 0.32) / 0.68
                let base = y * (0.92 + max(0, field - 0.92) * CGFloat((i * 37) % 59) / 58)
                if base < y * 0.94 { continue }
                let phase = u * 21 + base * 0.08 - (animated ? clock.elapsed * 1.9 : 0)
                let wave = sin(phase) + 0.23 * sin(phase * 2.7 + u * 5)
                let lean = (2 + (3 + (animated ? energy * 7 : 0)) * wave) * scale
                let blade = wave > 0.25 ? bright : dark
                let height = CGFloat(4 + i % 5) * scale
                blade.move(to: CGPoint(x: x, y: base))
                blade.curve(
                    to: CGPoint(x: x + lean, y: base - height),
                    controlPoint1: CGPoint(x: x, y: base - height * 0.5),
                    controlPoint2: CGPoint(x: x + lean * 0.5, y: base - height * 0.7))
            }
            for (path, ink) in [(bright, 0xf1d88f), (dark, 0xa48c50)] {
                color(ink).setStroke()
                path.lineWidth = max(0.7, 1.3 * scale)
                path.stroke()
            }
        }
        polygon(0x858951, [(0, y * 0.95), (w * 0.32, y * 1.02), (w, y * 0.9), (w, y * 1.25), (0, y * 1.25)])
        polygon(0x4c6043, [(0, y * 1.03), (w * 0.55, y * 1.16), (w, y), (w, y * 1.36), (0, y * 1.36)])
        polygon(
            0x263e34, [(0, y * 1.11), (w * 0.32, y * 1.21), (w * 0.76, y * 1.04), (w, y * 1.1), (w, h), (0, h)])
        polygon(
            0x172b27,
            [(0, y * 1.27), (w * 0.34, y * 1.25), (w * 0.66, y * 1.14), (w, y * 1.24), (w, h), (0, h)])
        for (u, factor, lean) in [
            (0.09, 0.82, -13.0), (0.124, 1.0, 6.0), (0.15, 0.75, 16.0), (0.53, 0.55, -4.0), (0.546, 0.46, 8.0),
        ] {
            let x = w * u
            let base = y * (u < 0.2 ? 1.12 : 1.035)
            let a = scale * factor
            func trunk(_ t: CGFloat) -> CGFloat { x + lean * a * t }
            for j in 0..<18 {
                let f = CGFloat(j)
                let t = 0.44 + 0.034 * f
                let radius = (14 + 12 * sin(t * 3.1)) * a
                let ink = [0x38553f, 0x486541, 0x657944, 0x84914b][j / 5]
                oval(ink, trunk(t) + sin(f * 13.8) * radius * 0.52, base - 177 * a * t, radius * 0.76, radius)
            }
            polygon(0xe4e0c3, [(x - 3 * a, base), (trunk(0.82), base - 145 * a), (x + 2.6 * a, base)])
            for j in 0..<9 {
                let t = CGFloat(j) * 0.064 + 0.03
                let left = trunk(t)
                let mark = base - 177 * a * t
                let d = a * (j.isMultiple(of: 2) ? 1 : -1)
                polygon(0x314337, [(left - 3 * d, mark), (left + d, mark + a), (left - 3 * d, mark + 2 * a)])
            }
        }
    }

    private func color(_ rgb: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

/// Static overview for tracks without artwork.
@MainActor
final class AudioBars: NSView {
    var values: [CGFloat] = [] { didSet { needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty, bounds.height > 0 else { return }
        let step = bounds.width / CGFloat(values.count)
        let width = max(1, step * 0.52)
        let bars = NSBezierPath()
        for (i, power) in values.enumerated() {
            let height = max(width, bounds.height * power)
            let x = (CGFloat(i) + 0.5) * step
            bars.appendRoundedRect(
                NSRect(x: x - width / 2, y: bounds.midY - height / 2, width: width, height: height),
                xRadius: width / 2, yRadius: width / 2)
        }
        NSColor.secondaryLabelColor.withAlphaComponent(0.52).setFill()
        bars.fill()
    }
}

@MainActor
class AudioButton: NSButton {
    var handler: (() -> Void)?
    var fill: NSColor? { didSet { refresh() } }
    private(set) var hovering = false
    var hoverTint: NSColor = .labelColor
    private var isHeart = false
    func setFavourite(_ active: Bool, size: CGFloat = 16) {
        isHeart = true
        state = active ? .on : .off
        hoverTint = .systemPink
        symbol(
            active ? "heart.fill" : "heart", active ? "Remove from Favourites" : "Add to Favourites",
            size)
        refresh()
    }
    override var isEnabled: Bool { didSet { refresh() } }
    private var region: NSTrackingArea?
    init(_ icon: String, _ label: String, _ size: CGFloat = 17, text: String = "") {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        imagePosition = text.isEmpty ? .imageOnly : .imageLeading
        title = text.isEmpty ? "" : "  " + text
        font = .systemFont(ofSize: 13, weight: .medium)
        symbol(icon, label, size)
        target = self
        action = #selector(press)
    }
    required init?(coder: NSCoder) { fatalError() }
    func symbol(_ name: String, _ label: String, _ size: CGFloat = 17) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
        toolTip = label
        setAccessibilityLabel(label)
    }
    @objc private func press() { handler?() }
    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }
    override func updateTrackingAreas() {
        if let region { removeTrackingArea(region) }
        super.updateTrackingAreas()
        let next = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
            owner: self)
        addTrackingArea(next)
        region = next
    }
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        refresh()
    }
    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }
    override func mouseEntered(with event: NSEvent) {
        hovering = true
        refresh()
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        refresh()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }
    private func refresh() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let hot = hovering && isEnabled
            if isHeart {
                contentTintColor = state == .on || hot ? .systemPink : .labelColor
            }
            let color: NSColor
            if isHighlighted && isEnabled {
                color =
                    fill?.alphaComponent ?? 0 > 0.85
                    ? fill?.blended(withFraction: 0.28, of: .black) ?? .gray
                    : hoverTint.withAlphaComponent(0.30)
            } else if hot, let fill, fill.alphaComponent > 0.85 {
                color = fill.blended(withFraction: 0.18, of: .black) ?? fill
            } else if hot {
                color = isHeart ? hoverTint.withAlphaComponent(0.22) : hoverTint.mediaHoverFill
            } else {
                color = fill ?? .clear
            }
            layer?.backgroundColor = color.cgColor
        }
    }
}

@MainActor
final class AudioTextButton: AudioButton {
    override func draw(_ dirtyRect: NSRect) {
        if !title.isEmpty, imagePosition == .imageLeading, let cell {
            let inset = max(5, (bounds.width - cell.cellSize.width) / 2)
            cell.draw(withFrame: bounds.insetBy(dx: inset, dy: 0), in: self)
        } else {
            super.draw(dirtyRect)
        }
    }
}

@MainActor
func audioLabel(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSTextField {
    let label = NSTextField(labelWithString: "")
    label.font = .systemFont(ofSize: size, weight: weight)
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1
    return label
}

func audioTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < 1e10 else { return "–:––" }
    let n = Int(seconds)
    return n >= 3600
        ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
        : String(format: "%d:%02d", n / 60, n % 60)
}
