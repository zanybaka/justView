import Foundation

protocol SoftwareUpdating: AnyObject {
    func scheduleDeferredUpdateCheckIfNeeded()
    func checkForUpdates()
    func preferencesDidChange()
}

enum UpdateConfiguration {
    /// A Sparkle EdDSA public key is 32 base64-encoded bytes. Sparkle shows an error alert when
    /// started with anything else, so update UI is hidden in that case.
    static func isValidPublicKey(_ key: String?) -> Bool {
        key.flatMap { Data(base64Encoded: $0) }?.count == 32
    }

    static var isConfigured: Bool {
        isValidPublicKey(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
    }
}

final class NoopSoftwareUpdater: SoftwareUpdating {
    func scheduleDeferredUpdateCheckIfNeeded() {}
    func checkForUpdates() {}
    func preferencesDidChange() {}
}

#if !JUSTVIEW_NO_SPARKLE
import Sparkle

@MainActor
final class SparkleSoftwareUpdater: SoftwareUpdating {
    private var controller: SPUStandardUpdaterController?
    private let preferences: Preferences

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func scheduleDeferredUpdateCheckIfNeeded() {
        guard preferences.sparkleAutoCheck else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in
            // The user may have switched checks off while the timer was running.
            guard let self, self.preferences.sparkleAutoCheck else { return }
            self.startIfNeeded()
            self.controller?.updater.checkForUpdatesInBackground()
        }
    }

    func checkForUpdates() {
        startIfNeeded()
        controller?.checkForUpdates(nil)
    }

    func preferencesDidChange() {
        controller?.updater.automaticallyChecksForUpdates = preferences.sparkleAutoCheck
    }

    private func startIfNeeded() {
        if controller == nil {
            controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        }
        controller?.startUpdater()
        preferencesDidChange()
    }
}
#endif