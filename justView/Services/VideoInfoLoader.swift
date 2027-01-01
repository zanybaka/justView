import AVFoundation

enum VideoInfoLoader {
    static func load(_ snapshot: ImageInfoSnapshot) async -> ImageInfoSnapshot {
        var details = snapshot
        let asset = AVURLAsset(url: snapshot.fileURL)
        if let duration = try? await asset.load(.duration), duration.seconds.isFinite {
            details.duration = timestamp(duration.seconds)
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
            let display = CGRect(origin: .zero, size: size).applying(transform)
            details.pixelWidth = Int(exactly: display.width.rounded())
            details.pixelHeight = Int(exactly: display.height.rounded())
        }
        return details
    }

    static func timestamp(_ seconds: Double) -> String {
        guard let s = Int(exactly: seconds.rounded(.down)), s >= 0 else { return "–:––" }
        if s >= 3600 { return String(format: "%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%ld:%02ld", s / 60, s % 60)
    }
}
