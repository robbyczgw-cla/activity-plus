import ActivityCore
import SwiftUI

@main
struct ActivityPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let monitor = Monitor.shared

    // Before any view or service reads (and thereby stores) its defaults.
    init() { WelcomeView.markIfFirstLaunch() }

    var body: some Scene {
        Window("Activity+", id: "main") {
            ContentView()
                .environment(monitor)
                .environment(AppServices.shared)
                .modifier(MainWindowAppearance())
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .appInfo) { CheckForUpdatesButton() }
            GoCommands()
        }


        Settings {
            SettingsView().environment(monitor).environment(AppServices.shared)
        }
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(AppPresence.current.showsDock ? .regular : .accessory)
        MainActor.assumeIsolated {
            UnitPreferences.apply()
            Format.locale = .current
            _ = Updates.shared
            AppServices.shared.attach(to: Monitor.shared)
            HelperClient.shared.attach(to: Monitor.shared)
            Monitor.shared.start()
            ShareServer.shared.start(); RemoteMachinesModel.shared.start()
            StatusItemsController.shared.start()
            if !SnapshotRunner.isActive || ProcessInfo.processInfo.environment["ACTIVITYPLUS_NOTCH_DEMO"] != nil { NotchController.shared.start() }
            SnapshotRunner.runIfRequested()
            // Started at login (or asked not to): stay in the menu bar only.
            let hidden = ProcessInfo.processInfo.environment["ACTIVITYPLUS_HIDDEN"] != nil
                || (UserDefaults.standard.object(forKey: "openWindowAtLaunch") as? Bool == false)
            if hidden {
                // Ordered out, not closed: the window (and SwiftUI's open-window action) stays available.
                DispatchQueue.main.async { NSApp.windows.first { $0.title == "Activity+" }?.orderOut(nil) }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppServices.shared.history.flush()
            AppServices.shared.volumeController.stopAll()
            GPUCauseFinder.shared.restore()
        }
    }

    /// Closing the window keeps Activity+ running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A click on the Dock icon brings the window back (the only way in when the menu bar is off).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { WindowOpener.openMain() } }
        return true
    }
}
