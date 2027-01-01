import AppKit
import AVFoundation

/// Keep AVKit out of the launch dependency graph. Its only use is the public
/// AVRoutePickerView, created after the first video frame. Tests import AVKit
/// directly to check the picker, its player and both delegate callbacks.
@MainActor
final class AirPlayButton: NSView {
    var onPresentation: ((Bool) -> Void)?
    private var picker: NSView?

    init(player: AVPlayer) {
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 36))
        guard let kit = Bundle(path: "/System/Library/Frameworks/AVKit.framework"),
              let type = kit.classNamed("AVRoutePickerView") as? NSView.Type else {
            isHidden = true
            return
        }
        let view = type.init(frame: bounds.insetBy(dx: 3, dy: 3))
        view.setValue(false, forKey: "routePickerButtonBordered")
        view.setValue(player, forKey: "player")
        view.setValue(self, forKey: "delegate")
        view.toolTip = "AirPlay"
        picker = view
        addSubview(view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func activate() {
        guard let picker else { return }
        if !picker.accessibilityPerformPress() {
            picker.subviews.compactMap { $0 as? NSButton }.first?.performClick(nil)
        }
    }

    func disconnect() {
        picker?.setValue(nil, forKey: "delegate")
        picker?.setValue(nil, forKey: "player")
    }

    @objc func routePickerViewWillBeginPresentingRoutes(_ sender: NSView) { onPresentation?(true) }
    @objc func routePickerViewDidEndPresentingRoutes(_ sender: NSView) { onPresentation?(false) }
}
