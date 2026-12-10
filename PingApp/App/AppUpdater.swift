import AppKit
import Observation
import Sparkle

/// In-app updates through Sparkle. The feed and the public key come from Info.plist.
///
/// Only release builds update themselves: `scripts/release.sh` fills in the repo to
/// check. Local builds, tests and `-profile` instances never do.
@MainActor
@Observable
final class AppUpdater: NSObject {
    static let shared = AppUpdater()

    /// The version a scheduled check found, until the user has dealt with it.
    private(set) var availableVersion: String?
    var automaticallyChecks = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    var isEnabled: Bool { controller != nil }
    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    private override init() {
        super.init()
        let repo = Bundle.main.object(forInfoDictionaryKey: "PingReleasesRepo") as? String ?? ""
        guard !repo.isEmpty, !isRunningTests, Profile.name == nil else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
        self.controller = controller
    }

    func checkForUpdates() {
        // A menu bar app has to activate itself or the window opens behind others.
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }
}

/// "Gentle reminders": a menu bar app has no Dock icon, so rather than letting a
/// scheduled update window appear unnoticed behind other apps, offer it in the menu.
extension AppUpdater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { availableVersion = version }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { availableVersion = nil }
    }
}
