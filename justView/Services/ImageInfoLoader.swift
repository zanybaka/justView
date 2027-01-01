import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ImageInfoSnapshot: Sendable, Equatable {
    let fileURL: URL
    let fileName: String
    let formatTitle: String
    let byteSize: Int64?
    var duration: String?
    var pixelWidth: Int?
    var pixelHeight: Int?
    let orientationTitle: String?
    let capturedAt: String?
    let cameraLine: String?
    let exposureLine: String?

    var dimensionLine: String? {
        guard let pixelWidth, let pixelHeight else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var hasCaptureDetails: Bool {
        capturedAt != nil || cameraLine != nil || exposureLine != nil
    }
}

enum ImageInfoLoader {
    nonisolated static func load(url: URL) -> ImageInfoSnapshot {
        let fileName = url.lastPathComponent
        let formatTitle = formatTitle(for: url)
        let byteSize = fileByteSize(url: url)
        var pixelWidth: Int?
        var pixelHeight: Int?
        var orientationTitle: String?
        var capturedAt: String?
        var cameraLine: String?
        var exposureLine: String?

        if SupportedTypeRegistry.isSVG(url: url) {
            let metadata = try? ImageDecoder.metadata(url: url)
            pixelWidth = metadata?.pixelWidth
            pixelHeight = metadata?.pixelHeight
        } else if !SupportedTypeRegistry.isVideo(url: url),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let w = props[kCGImagePropertyPixelWidth] as? NSNumber,
               let h = props[kCGImagePropertyPixelHeight] as? NSNumber {
                pixelWidth = w.intValue
                pixelHeight = h.intValue
            }
            if let orient = props[kCGImagePropertyOrientation] as? NSNumber {
                orientationTitle = makeOrientationTitle(for: orient.intValue)
            }
            let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
            let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            capturedAt = exif[kCGImagePropertyExifDateTimeOriginal] as? String
                ?? exif[kCGImagePropertyExifDateTimeDigitized] as? String
            cameraLine = makeCameraLine(tiff: tiff, exif: exif)
            exposureLine = makeExposureLine(exif: exif)
        }

        return ImageInfoSnapshot(
            fileURL: url,
            fileName: fileName,
            formatTitle: formatTitle,
            byteSize: byteSize,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            orientationTitle: orientationTitle,
            capturedAt: capturedAt,
            cameraLine: cameraLine,
            exposureLine: exposureLine
        )
    }

    nonisolated static func formatByteCount(_ bytes: Int64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: bytes)
    }

    private nonisolated static func fileByteSize(url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let num = attrs[.size] as? NSNumber
        else { return nil }
        return num.int64Value
    }

    private nonisolated static func formatTitle(for url: URL) -> String {
        let ext = url.pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            return type.localizedDescription ?? ext.uppercased()
        }
        return "Image"
    }

    private nonisolated static func makeOrientationTitle(for value: Int) -> String? {
        switch value {
        case 1: return nil
        case 2: return "Mirrored horizontally"
        case 3: return "Rotated 180°"
        case 4: return "Mirrored vertically"
        case 5: return "Mirrored, then rotated 270°"
        case 6: return "Rotated 90° clockwise"
        case 7: return "Mirrored, then rotated 90°"
        case 8: return "Rotated 90° counterclockwise"
        default: return "Orientation \(value)"
        }
    }

    private nonisolated static func makeCameraLine(tiff: [CFString: Any], exif: [CFString: Any]) -> String? {
        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lens = exif[kCGImagePropertyExifLensModel] as? String
        var parts: [String] = []
        if let make, !make.isEmpty { parts.append(make) }
        if let model, !model.isEmpty, model != make {
            parts.append(model)
        } else if parts.isEmpty, let model, !model.isEmpty {
            parts.append(model)
        }
        if let lens, !lens.isEmpty {
            parts.append(lens)
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    private nonisolated static func makeExposureLine(exif: [CFString: Any]) -> String? {
        var parts: [String] = []
        if let f = exif[kCGImagePropertyExifFNumber] as? NSNumber {
            parts.append("ƒ/\(formatExposureNumber(f.doubleValue))")
        }
        if let iso = exif[kCGImagePropertyExifISOSpeedRatings] as? NSNumber {
            parts.append("ISO \(iso.intValue)")
        } else if let isoArr = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = isoArr.first {
            parts.append("ISO \(first.intValue)")
        }
        if let exposure = exif[kCGImagePropertyExifExposureTime] as? NSNumber {
            let t = exposure.doubleValue
            if t >= 1 {
                parts.append("\(formatExposureNumber(t)) s")
            } else if t > 0 {
                parts.append("1/\(Int((1 / t).rounded())) s")
            }
        }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? NSNumber {
            parts.append("\(formatExposureNumber(focal.doubleValue)) mm")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    private nonisolated static func formatExposureNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}