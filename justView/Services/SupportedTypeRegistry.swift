import Foundation
import UniformTypeIdentifiers

enum SupportedTypeRegistry {
    /// Canonical UTIs declared in code and Info.plist.
    private static let imageUTIs: [String] = [
        "public.jpeg",
        "public.png",
        "public.tiff",
        "com.microsoft.bmp",
        "com.compuserve.gif",
        "com.microsoft.ico",
        "com.adobe.photoshop-image",
        "public.jpeg-2000",
        "com.truevision.tga-image",
        "com.apple.icns",
        "public.xbitmap-image",
        "com.sgi.sgi-image",
        "com.ilm.openexr-image",
        "public.camera-raw-image",
        "public.heic",
        "public.heif",
        "org.webmproject.webp",
        "public.avif",
        UTType.svg.identifier,
    ]

    private static let movieTypes = [
        "mp4": "public.mpeg-4",
        "mov": "com.apple.quicktime-movie",
        "m4v": "com.apple.m4v-video",
    ]
    static let audioUTIs = [
        "public.mp3", "com.apple.m4a-audio", "public.aac-audio", "org.xiph.flac",
        "public.aiff-audio", "com.microsoft.waveform-audio", "com.apple.coreaudio-format",
        "public.m3u-playlist",
    ]
    static let supportedUTIs = imageUTIs + movieTypes.values.sorted() + audioUTIs

    static func isSVG(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "svg" || ext == "svgz"
    }

    static func isVideo(url: URL) -> Bool {
        movieTypes[url.pathExtension.lowercased()] != nil
    }

    /// Types the "Set as Default Viewer" button claims.
    static let defaultViewerUTIs = ["public.jpeg", "public.png", "public.heic"]

    private static let imageTypes = Set(imageUTIs.compactMap { UTType($0) })
    static let supportedUTTypeSet = Set(supportedUTIs.compactMap { UTType($0) })

    static func isSupported(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if movieTypes[ext] != nil { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return imageTypes.contains { type.conforms(to: $0) }
    }

    /// Finder/drag/open paths: supported extension and a regular file (not a directory).
    static func sanitizedOpenableURLs(_ urls: [URL]) -> [URL] {
        urls.map { $0.resolvingSymlinksInPath() }.filter { url in
            guard url.isFileURL, isSupported(url: url) else { return false }
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    /// UTIs from Info.plist CFBundleDocumentTypes for parity tests.
    static func utisFromInfoPlist(bundle: Bundle = .main) -> Set<String> {
        guard let types = bundle.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] else {
            return []
        }
        var result = Set<String>()
        for entry in types {
            if let contentTypes = entry["LSItemContentTypes"] as? [String] {
                result.formUnion(contentTypes)
            }
        }
        return result
    }
}