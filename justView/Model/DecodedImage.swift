import CoreGraphics
import Foundation

enum ImageContent: Sendable {
    case bitmap(CGImage)
    case svg(SVGImage)

    var size: CGSize {
        switch self {
        case .bitmap(let image): CGSize(width: image.width, height: image.height)
        case .svg(let image): image.size
        }
    }
}

struct DecodedImage: Sendable {
    let content: ImageContent
    /// Original pixel dimensions or the SVG canvas size at 100%.
    let sourcePixelWidth: Int
    let sourcePixelHeight: Int
    let isFullResolution: Bool

    var pixelWidth: Int {
        if case .bitmap(let bitmap) = content { return bitmap.width }
        return sourcePixelWidth
    }

    var pixelHeight: Int {
        if case .bitmap(let bitmap) = content { return bitmap.height }
        return sourcePixelHeight
    }

    var byteCost: Int {
        switch content {
        case .bitmap(let image): image.bytesPerRow * image.height
        case .svg(let image): image.byteCost
        }
    }

    var isDisplayAlreadyAtSourceResolution: Bool {
        pixelWidth >= sourcePixelWidth && pixelHeight >= sourcePixelHeight
    }
}

extension Notification.Name {
    static let sessionDidChangeCurrentURL = Notification.Name("justView.sessionDidChangeCurrentURL")
    static let sessionDidUpdateDisplay = Notification.Name("justView.sessionDidUpdateDisplay")
    static let viewerDidDisplay = Notification.Name("justView.viewerDidDisplay")
}