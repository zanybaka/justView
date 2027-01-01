import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageDecoderError: Error, LocalizedError, Equatable {
    case cannotOpen
    case cannotDecode
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .cannotOpen:
            return "The image file could not be opened."
        case .cannotDecode:
            return "This image format is not supported or the file may be damaged."
        case .tooLarge:
            return "This image is too large to display safely."
        }
    }
}

struct ImageMetadata: Sendable {
    let pixelWidth: Int
    let pixelHeight: Int
}

enum ImageDecoder {
    /// Upper bound for source dimensions (decompression bomb mitigation).
    static let maxSourcePixelDimension = 32_768
    static let maxEstimatedRGBABytes = 512 * 1024 * 1024

    #if DEBUG
    /// Counts `CGImageSourceCreateWithURL` for regression tests (DEBUG tests only).
    private(set) static var imageSourceOpenCountForTesting = 0

    static func resetImageSourceOpenCountForTesting() {
        imageSourceOpenCountForTesting = 0
    }
    #endif

    nonisolated static func metadata(url: URL) throws -> ImageMetadata {
        if SupportedTypeRegistry.isSVG(url: url) {
            return try SVGImage(url: url).metadata
        }
        let props = try sourceProperties(url: url)
        return ImageMetadata(pixelWidth: props.pixelWidth, pixelHeight: props.pixelHeight)
    }

    nonisolated static func decodeDisplay(
        url: URL,
        maxPixelSize: Int
    ) throws -> DecodedImage {
        try decode(url: url, maxPixelSize: max(1, maxPixelSize), full: false)
    }

    nonisolated static func decodeFull(url: URL) throws -> DecodedImage {
        try decode(url: url, maxPixelSize: nil, full: true)
    }

    /// ImageIO reports the concrete camera type (`com.canon.cr2-raw-image`), never the RAW base type.
    nonisolated static func isRAW(typeIdentifier: String) -> Bool {
        UTType(typeIdentifier)?.conforms(to: .rawImage) == true
    }

    nonisolated static func isPreviewLargeEnough(
        previewMaxSide: Int,
        targetMaxSide: Int,
        sourceMaxSide: Int
    ) -> Bool {
        previewMaxSide >= min(targetMaxSide, sourceMaxSide)
    }

    private nonisolated static func thumbnail(
        _ source: CGImageSource,
        maxPixelSize: Int,
        fromImageAlways: Bool
    ) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: fromImageAlways,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private struct SourceProps {
        let pixelWidth: Int
        let pixelHeight: Int
        let isRAW: Bool
    }

    private nonisolated static func sourceProperties(url: URL) throws -> SourceProps {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = openImageSource(url: url, options: options) else {
            throw ImageDecoderError.cannotOpen
        }
        return try readProps(from: source)
    }

    private nonisolated static func openImageSource(url: URL, options: [CFString: Any]) -> CGImageSource? {
        #if DEBUG
        imageSourceOpenCountForTesting += 1
        #endif
        return CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary)
    }

    private nonisolated static func readProps(from source: CGImageSource) throws -> SourceProps {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw ImageDecoderError.cannotOpen
        }
        var w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        var h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        // EXIF 5...8 turn the picture a quarter: report dimensions as they are shown.
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5 ... 8).contains(orientation) { swap(&w, &h) }
        let uti = CGImageSourceGetType(source) as String? ?? ""
        let sourceProps = SourceProps(pixelWidth: w, pixelHeight: h, isRAW: isRAW(typeIdentifier: uti))
        try validateDimensions(sourceProps)
        return sourceProps
    }

    private nonisolated static func validateDimensions(_ props: SourceProps) throws {
        guard props.pixelWidth > 0, props.pixelHeight > 0 else {
            throw ImageDecoderError.cannotDecode
        }
        if props.pixelWidth > maxSourcePixelDimension || props.pixelHeight > maxSourcePixelDimension {
            throw ImageDecoderError.tooLarge
        }
        let estimated = Int64(props.pixelWidth) * Int64(props.pixelHeight) * 4
        if estimated > Int64(maxEstimatedRGBABytes) {
            throw ImageDecoderError.tooLarge
        }
    }

    private nonisolated static func decode(
        url: URL,
        maxPixelSize: Int?,
        full: Bool
    ) throws -> DecodedImage {
        if SupportedTypeRegistry.isSVG(url: url) {
            let svg = try SVGImage(url: url)
            return DecodedImage(
                content: .svg(svg),
                sourcePixelWidth: svg.metadata.pixelWidth,
                sourcePixelHeight: svg.metadata.pixelHeight,
                isFullResolution: true
            )
        }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = openImageSource(url: url, options: options) else {
            throw ImageDecoderError.cannotOpen
        }
        let props = try readProps(from: source)
        let cappedSide = min(max(props.pixelWidth, props.pixelHeight), maxSourcePixelDimension)
        let thumbnailMax = maxPixelSize ?? cappedSide
        // RAW: the first paint uses the embedded preview when it is large enough;
        // otherwise, and always for full resolution, the RAW is developed.
        var cgImage: CGImage?
        if props.isRAW, !full {
            let preview = thumbnail(source, maxPixelSize: thumbnailMax, fromImageAlways: false)
            if let preview, isPreviewLargeEnough(
                previewMaxSide: max(preview.width, preview.height),
                targetMaxSide: thumbnailMax,
                sourceMaxSide: cappedSide
            ) {
                cgImage = preview
            }
        }
        guard let cgImage = cgImage ?? thumbnail(source, maxPixelSize: thumbnailMax, fromImageAlways: true) else {
            throw ImageDecoderError.cannotDecode
        }
        return DecodedImage(
            content: .bitmap(cgImage),
            sourcePixelWidth: props.pixelWidth,
            sourcePixelHeight: props.pixelHeight,
            isFullResolution: full
        )
    }
}