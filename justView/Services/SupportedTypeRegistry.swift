import Foundation
import UniformTypeIdentifiers

enum SupportedTypeRegistry {
    /// Canonical UTIs declared in code and Info.plist.
    static let supportedUTIs: [String] = [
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
    ]

    /// Types the "Set as Default Viewer" button claims.
    static let defaultViewerUTIs = ["public.jpeg", "public.png", "public.heic"]

    static var supportedUTTypeSet: Set<UTType> {
        Set(supportedUTIs.compactMap { UTType($0) })
    }

    static func isSupported(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return supportedUTTypeSet.contains { type.conforms(to: $0) }
    }

    /// Finder/drag/open paths: supported extension and a regular file (not a directory).
    static func sanitizedOpenableURLs(_ urls: [URL]) -> [URL] {
        urls.map { $0.resolvingSymlinksInPath() }.filter { url in
            guard isSupported(url: url) else { return false }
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