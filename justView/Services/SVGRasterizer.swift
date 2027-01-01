import AppKit
import Foundation
import zlib

/// SVG is not an ImageIO format. AppKit rasterizes it (`_NSSVGImageRep`) into the same bitmap path as photos.
enum SVGRasterizer {
    /// Compressed and uncompressed SVG larger than this is refused (gzip-bomb and huge-text guard).
    static let maxFileBytes = 32 * 1024 * 1024

    private static let rasterLock = NSLock()

    static func isSVG(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "svg" || ext == "svgz"
    }

    static func sourcePixelSize(url: URL) throws -> (width: Int, height: Int) {
        let data = try fileData(url: url)
        try rejectOversizedDeclaration(data)
        rasterLock.lock()
        defer { rasterLock.unlock() }
        return try pixelSize(of: try nsImage(data))
    }

    static func decode(url: URL, maxPixelSize: Int?, full: Bool) throws -> DecodedImage {
        let data = try fileData(url: url)
        try rejectOversizedDeclaration(data)
        rasterLock.lock()
        defer { rasterLock.unlock() }
        let image = try nsImage(data)
        let source = try pixelSize(of: image)
        let raster = rasterSize(source: source, maxPixelSize: maxPixelSize, full: full)
        let cg = try render(image, width: raster.width, height: raster.height)
        return DecodedImage(
            cgImage: cg,
            pixelWidth: cg.width,
            pixelHeight: cg.height,
            sourcePixelWidth: source.width,
            sourcePixelHeight: source.height,
            isFullResolution: full
        )
    }

    /// Gzip inflate with a hard output cap. SVGZ uses this; tests pass a smaller cap.
    static func inflateGzip(_ data: Data, maxBytes: Int = maxFileBytes) throws -> Data {
        guard maxBytes > 0, data.count >= 10, data.first == 0x1f, data.dropFirst().first == 0x8b else {
            throw ImageDecoderError.cannotDecode
        }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            16 + MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw ImageDecoderError.cannotDecode }
        defer { inflateEnd(&stream) }

        var output = Data()
        output.reserveCapacity(min(maxBytes, max(data.count * 2, 1024)))
        let chunk = 16 * 1024
        var buffer = [UInt8](repeating: 0, count: chunk)
        var failed: ImageDecoderError?
        var finished = false

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                failed = .cannotDecode
                return
            }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while failed == nil, !finished {
                let code: Int32 = buffer.withUnsafeMutableBytes { buf in
                    guard let out = buf.bindMemory(to: UInt8.self).baseAddress else { return Z_MEM_ERROR }
                    stream.next_out = out
                    stream.avail_out = uInt(buf.count)
                    let code = inflate(&stream, Z_NO_FLUSH)
                    let count = buf.count - Int(stream.avail_out)
                    if count > 0 {
                        let room = maxBytes - output.count
                        if count > room {
                            failed = .tooLarge
                            return code
                        }
                        output.append(out, count: count)
                    }
                    return code
                }
                if failed != nil { break }
                if code == Z_STREAM_END {
                    finished = true
                } else if code != Z_OK {
                    failed = .cannotDecode
                } else if stream.avail_in == 0, stream.avail_out == uInt(chunk) {
                    // No input left and this call wrote nothing: don't spin.
                    failed = .cannotDecode
                }
            }
        }

        if let failed { throw failed }
        guard finished, !output.isEmpty else { throw ImageDecoderError.cannotDecode }
        return output
    }

    private static func fileData(url: URL) throws -> Data {
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if fileSize > maxFileBytes { throw ImageDecoderError.tooLarge }
        let data: Data
        do {
            data = try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            throw ImageDecoderError.cannotOpen
        }
        if data.count > maxFileBytes { throw ImageDecoderError.tooLarge }
        if url.pathExtension.lowercased() == "svgz" {
            return try inflateGzip(data)
        }
        return data
    }

    private static func nsImage(_ data: Data) throws -> NSImage {
        guard let image = NSImage(data: data) else { throw ImageDecoderError.cannotDecode }
        return image
    }

    /// Declared width/height/viewBox above the photo caps never reaches NSImage (a huge width hangs rasterization).
    private static func rejectOversizedDeclaration(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return
        }
        guard let tag = firstSVGOpenTag(in: text) else { return }
        let attrs = parseAttributes(tag)
        var width = cssPixels(attrs["width"])
        var height = cssPixels(attrs["height"])
        if width == nil || height == nil, let box = viewBoxSize(attrs["viewbox"]) {
            if width == nil { width = box.width }
            if height == nil { height = box.height }
        }
        switch (width, height) {
        case let (w?, h?):
            try rejectIfOversized(width: w, height: h)
        case let (w?, nil):
            try rejectIfOversized(width: w, height: 1)
        case let (nil, h?):
            try rejectIfOversized(width: 1, height: h)
        case (nil, nil):
            break
        }
    }

    private static func rejectIfOversized(width: Double, height: Double) throws {
        let maxDim = Double(ImageDecoder.maxSourcePixelDimension)
        let area = width * height * 4
        if !width.isFinite || !height.isFinite || !area.isFinite
            || width > maxDim || height > maxDim
            || area > Double(ImageDecoder.maxEstimatedRGBABytes) {
            throw ImageDecoderError.tooLarge
        }
    }

    private static func pixelSize(of image: NSImage) throws -> (width: Int, height: Int) {
        let size = image.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            throw ImageDecoderError.cannotDecode
        }
        try rejectIfOversized(width: size.width, height: size.height)
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        try rejectIfOversized(width: Double(width), height: Double(height))
        return (width, height)
    }

    private static func rasterSize(
        source: (width: Int, height: Int),
        maxPixelSize: Int?,
        full: Bool
    ) -> (width: Int, height: Int) {
        let sourceLong = max(source.width, source.height)
        let targetLong: Int
        if full {
            targetLong = sourceLong
        } else {
            targetLong = min(sourceLong, max(1, maxPixelSize ?? sourceLong))
        }
        let scale = Double(targetLong) / Double(sourceLong)
        return (
            max(1, Int((Double(source.width) * scale).rounded())),
            max(1, Int((Double(source.height) * scale).rounded()))
        )
    }

    private static func render(_ image: NSImage, width: Int, height: Int) throws -> CGImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw ImageDecoderError.cannotDecode
        }
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else {
            throw ImageDecoderError.cannotDecode
        }
        NSGraphicsContext.current = graphics
        graphics.imageInterpolation = .high
        graphics.cgContext.clear(CGRect(x: 0, y: 0, width: width, height: height))
        image.draw(
            in: NSRect(x: 0, y: 0, width: width, height: height),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )
        guard let cg = rep.cgImage else { throw ImageDecoderError.cannotDecode }
        return cg
    }

    private static func firstSVGOpenTag(in text: String) -> String? {
        var search = text.startIndex
        while let range = text.range(of: "<svg", options: .caseInsensitive, range: search ..< text.endIndex) {
            let after = range.upperBound
            if after < text.endIndex {
                let ch = text[after]
                if ch == ":" || ch == ">" || ch == "/" || ch.isWhitespace {
                    return openTag(in: text, from: range.lowerBound)
                }
            }
            search = after
        }
        return nil
    }

    private static func openTag(in text: String, from start: String.Index) -> String? {
        var i = start
        var quote: Character?
        while i < text.endIndex {
            let ch = text[i]
            if let open = quote {
                if ch == open { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == ">" {
                return String(text[start ... i])
            }
            i = text.index(after: i)
        }
        return nil
    }

    private static func parseAttributes(_ tag: String) -> [String: String] {
        var result: [String: String] = [:]
        var i = tag.startIndex
        while i < tag.endIndex, tag[i] != ">" && !tag[i].isWhitespace {
            i = tag.index(after: i)
        }
        while i < tag.endIndex {
            while i < tag.endIndex, tag[i].isWhitespace { i = tag.index(after: i) }
            if i >= tag.endIndex || tag[i] == ">" || tag[i] == "/" { break }
            let nameStart = i
            while i < tag.endIndex, tag[i] != "=", !tag[i].isWhitespace, tag[i] != ">", tag[i] != "/" {
                i = tag.index(after: i)
            }
            let name = tag[nameStart ..< i].lowercased()
            while i < tag.endIndex, tag[i].isWhitespace { i = tag.index(after: i) }
            guard i < tag.endIndex, tag[i] == "=" else { continue }
            i = tag.index(after: i)
            while i < tag.endIndex, tag[i].isWhitespace { i = tag.index(after: i) }
            guard i < tag.endIndex else { break }
            let quote = tag[i]
            if quote == "\"" || quote == "'" {
                i = tag.index(after: i)
                let valueStart = i
                while i < tag.endIndex, tag[i] != quote { i = tag.index(after: i) }
                result[name] = String(tag[valueStart ..< i])
                if i < tag.endIndex { i = tag.index(after: i) }
            } else {
                let valueStart = i
                while i < tag.endIndex, !tag[i].isWhitespace, tag[i] != ">" {
                    i = tag.index(after: i)
                }
                result[name] = String(tag[valueStart ..< i])
            }
        }
        return result
    }

    /// CSS length → pixels. Percent and non-positive values are ignored so viewBox can apply.
    private static func cssPixels(_ raw: String?) -> Double? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !text.isEmpty else {
            return nil
        }
        if text.hasSuffix("%") { return nil }
        let units: [(String, Double)] = [
            ("px", 1),
            ("in", 96),
            ("cm", 96 / 2.54),
            ("mm", 96 / 25.4),
            ("pt", 96 / 72),
            ("pc", 16),
        ]
        var factor = 1.0
        for (unit, unitFactor) in units where text.hasSuffix(unit) {
            text = String(text.dropLast(unit.count))
            factor = unitFactor
            break
        }
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value.isFinite, value > 0 else {
            return nil
        }
        return value * factor
    }

    private static func viewBoxSize(_ raw: String?) -> (width: Double, height: Double)? {
        guard let raw else { return nil }
        let parts = raw.split { $0 == "," || $0.isWhitespace }.map(String.init)
        guard parts.count == 4,
              let width = Double(parts[2]),
              let height = Double(parts[3]),
              width.isFinite, height.isFinite, width > 0, height > 0
        else { return nil }
        return (width, height)
    }
}
