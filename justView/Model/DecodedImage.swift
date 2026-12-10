import CoreGraphics
import Foundation

struct DecodedImage: Sendable {
    let cgImage: CGImage
    /// Decoded bitmap dimensions.
    let pixelWidth: Int
    let pixelHeight: Int
    /// Original file pixel dimensions from ImageIO metadata.
    let sourcePixelWidth: Int
    let sourcePixelHeight: Int
    let isFullResolution: Bool

    var byteCost: Int {
        cgImage.bytesPerRow * cgImage.height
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