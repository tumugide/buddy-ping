import AppKit
import SwiftUI

@main
struct PingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environment(AppModel.shared)
                .environment(GIFLibrary.shared)
                .environment(AppUpdater.shared)
        } label: {
            MenuBarLabel(model: AppModel.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: IncomingPingPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningTests else { return }
        let model = AppModel.shared
        let panel = IncomingPingPanelController(model: model)
        model.presenter = panel
        self.panel = panel
        model.start()
        _ = AppUpdater.shared  // start checking at launch, not when the menu first opens
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !isRunningTests else { return }
        AppModel.shared.stop()
    }
}

/// The icon in the menu bar: the incoming emoji while ringing, a badge for queued pings,
/// a moon while focusing.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        if let ping = model.ringing.last {
            Text(ping.emoji)
        } else if !model.inbox.isEmpty {
            Text("\(Image(systemName: "bell.badge.fill")) \(model.inbox.count)")
        } else {
            if model.isFocused {
                Image(systemName: "moon.fill")
            } else {
                Image("MenuBarIcon").accessibilityLabel("Ping")
            }
        }
    }
}
