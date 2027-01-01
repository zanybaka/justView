import AppKit
import UniformTypeIdentifiers
import zlib

/// The decoder constructs the representation on its queue. After initialization
/// only the main actor accesses it, for on-screen drawing and printing.
final class SVGImage: @unchecked Sendable {
    private static let maxFileBytes = 32 * 1024 * 1024
    private static let decodeLock = NSLock()
    private let representation: NSImageRep
    let size: CGSize
    let byteCost: Int

    var metadata: ImageMetadata {
        ImageMetadata(
            pixelWidth: max(1, Int(size.width.rounded())),
            pixelHeight: max(1, Int(size.height.rounded()))
        )
    }

    init(url: URL) throws {
        let data = try Self.fileData(url: url)
        try Self.rejectOversizedDeclaration(data)
        Self.decodeLock.lock()
        defer { Self.decodeLock.unlock() }
        guard let rep = NSImage(data: data)?.representations.first,
              type(of: rep).imageUnfilteredTypes.contains(UTType.svg.identifier),
              rep.size.width.isFinite, rep.size.height.isFinite,
              rep.size.width > 0, rep.size.height > 0 else {
            throw ImageDecoderError.cannotDecode
        }
        try Self.checkDimensions(width: rep.size.width, height: rep.size.height)
        representation = rep
        size = rep.size
        // AppKit doesn't report the size of its parsed drawing.
        byteCost = max(data.count, 64 * 1024)
    }

    @MainActor
    func draw(in rect: CGRect) {
        representation.draw(in: rect)
    }

    private static func fileData(url: URL) throws -> Data {
        if let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, fileSize > maxFileBytes {
            throw ImageDecoderError.tooLarge
        }
        guard let file = try? FileHandle(forReadingFrom: url) else { throw ImageDecoderError.cannotOpen }
        defer { try? file.close() }
        guard let data = try file.read(upToCount: maxFileBytes + 1) else { throw ImageDecoderError.cannotDecode }
        guard data.count <= maxFileBytes else { throw ImageDecoderError.tooLarge }
        if url.pathExtension.lowercased() == "svgz" {
            return try inflateGzip(data)
        }
        return data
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

    /// Reject excessive dimensions before asking AppKit to parse the image.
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
        try checkDimensions(width: width ?? 1, height: height ?? 1)
    }

    /// Keep the per-side guard. The bitmap byte budget applies only to actual
    /// raster allocations, since a vector drawing never allocates its whole canvas.
    private static func checkDimensions(width: Double, height: Double) throws {
        let maxDim = Double(ImageDecoder.maxSourcePixelDimension)
        guard width.isFinite, height.isFinite, width <= maxDim, height <= maxDim else {
            throw ImageDecoderError.tooLarge
        }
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
