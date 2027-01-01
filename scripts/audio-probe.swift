import AVFoundation
import AppKit

/// Compile the same host against both versions. Measure the first advancing
/// player clock, including construction of the window, queue and controls.
@main struct AudioProbe {
    @MainActor static func main() async throws {
        alarm(CommandLine.arguments.count > 2 ? 40 : 12)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(contentRect: view.bounds, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.playback.player.isMuted = true
        view.open(URL(fileURLWithPath: CommandLine.arguments[1]))
        view.applyStyle(.minimal, persist: false)
        let limit = Date().addingTimeInterval(8)
        while view.playback.player.timeControlStatus != .playing
            || !(view.playback.player.currentTime().seconds > 0)
        {
            guard Date() < limit else { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for: .milliseconds(2))
        }
        print("playing")
        fflush(stdout)
        if CommandLine.arguments.count > 2 {
            try await snapshots(
                view, window, URL(fileURLWithPath: CommandLine.arguments[2]),
                stable: CommandLine.arguments[3] == "stable")
            return
        }
        try await Task.sleep(for: .seconds(1))
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { throw CocoaError(.fileReadUnknown) }
        let seconds = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
        let micros = Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)
        print(seconds * 1000 + micros / 1000, Double(usage.ru_maxrss) / 1_048_576)
    }
}

extension AudioProbe {
    /// Compare on the same display and OS so the system widgets rasterize identically.
    @MainActor static func snapshots(_ view: AudioView, _ window: NSWindow, _ root: URL, stable: Bool)
        async throws
    {
        view.playback.toggle()
        view.playback.seek(0)
        for width in [825, 1440] {
            window.setContentSize(NSSize(width: width, height: width == 825 ? 530 : 900))
            for style in AudioStyle.allCases {
                for appearance in style == .minimal ? [NSAppearance.Name.aqua, .darkAqua] : [.darkAqua] {
                    window.appearance = NSAppearance(named: appearance)
                    view.applyStyle(style, persist: false)
                    try await Task.sleep(for: .milliseconds(300))
                    view.layoutSubtreeIfNeeded()
                    let name = "\(width)-\(style.rawValue)-\(appearance.rawValue)"
                    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: image)
                    let url = root.appendingPathComponent(name + ".png")
                    try image.representation(using: .png, properties: [:])!.write(
                        to:
                            stable ? url : root.appendingPathComponent(name + "-new.png"))
                    if stable { continue }
                    let ref = NSBitmapImageRep(data: try Data(contentsOf: url))!
                    guard ref.pixelsWide == image.pixelsWide, ref.pixelsHigh == image.pixelsHigh else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    var diff = 0
                    var total = 0
                    for y in stride(from: 0, to: image.pixelsHigh, by: 6) {
                        for x in stride(from: 0, to: image.pixelsWide, by: 6) {
                            let a = ref.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                            let b = image.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                            if max(
                                abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent),
                                abs(a.blueComponent - b.blueComponent)) > 0.1
                            {
                                diff += 1
                            }
                            total += 1
                        }
                    }
                    let changed = Double(diff) / Double(total)
                    print(name, changed)
                    if changed > 0.01 { throw CocoaError(.fileReadCorruptFile) }
                }
            }
        }
    }
}
