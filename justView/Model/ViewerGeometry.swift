import AppKit
import CoreGraphics
import Foundation

enum ViewerGeometry {
    /// Stable Retina scale for layout (avoids 1.0 → 2.0 flip on first window frame).
    static func effectiveBackingScale(window: NSWindow?) -> CGFloat {
        let fallback = NSScreen.main?.backingScaleFactor ?? 2
        guard let window else { return fallback }
        let screenScale = window.screen?.backingScaleFactor ?? fallback
        return max(window.backingScaleFactor, screenScale)
    }

    /// Image size in points (pixels / backingScale).
    static func imageSizeInPoints(pixelWidth: Int, pixelHeight: Int, backingScale: CGFloat) -> CGSize {
        let scale = max(backingScale, 1)
        return CGSize(
            width: CGFloat(pixelWidth) / scale,
            height: CGFloat(pixelHeight) / scale
        )
    }

    /// Initial scale and whether image is "small" (no upscale).
    static func initialScale(
        imageSizePoints: CGSize,
        viewportSizePoints: CGSize
    ) -> (scale: CGFloat, isSmall: Bool) {
        guard imageSizePoints.width > 0, imageSizePoints.height > 0,
              viewportSizePoints.width > 0, viewportSizePoints.height > 0
        else {
            return (1, true)
        }
        let isSmall = imageSizePoints.width <= viewportSizePoints.width
            && imageSizePoints.height <= viewportSizePoints.height
        if isSmall {
            return (1, true)
        }
        let fit = min(
            viewportSizePoints.width / imageSizePoints.width,
            viewportSizePoints.height / imageSizePoints.height
        )
        return (fit, false)
    }

    static func fitScale(imageSizePoints: CGSize, viewportSizePoints: CGSize) -> CGFloat {
        initialScale(imageSizePoints: imageSizePoints, viewportSizePoints: viewportSizePoints).scale
    }

    /// Keep the image point under `anchor` fixed when scale changes (zoom-to-cursor).
    static func panOffset(
        afterZoomFrom oldScale: CGFloat,
        to newScale: CGFloat,
        imageSizePoints: CGSize,
        boundsMid: CGPoint,
        currentPan: CGPoint,
        anchor: CGPoint
    ) -> CGPoint {
        let oldW = imageSizePoints.width * oldScale
        let oldH = imageSizePoints.height * oldScale
        guard oldW > 0, oldH > 0 else { return currentPan }
        let center = CGPoint(x: boundsMid.x + currentPan.x, y: boundsMid.y + currentPan.y)
        let originX = center.x - oldW / 2
        let originY = center.y - oldH / 2
        let relX = (anchor.x - originX) / oldW
        let relY = (anchor.y - originY) / oldH
        let newW = imageSizePoints.width * newScale
        let newH = imageSizePoints.height * newScale
        let newCenterX = anchor.x - relX * newW + newW / 2
        let newCenterY = anchor.y - relY * newH + newH / 2
        return CGPoint(x: currentPan.x + (newCenterX - center.x), y: currentPan.y + (newCenterY - center.y))
    }
}