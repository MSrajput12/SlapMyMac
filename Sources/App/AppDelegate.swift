import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var isPrimaryInstance = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = otherRunningInstance() {
            // A second copy would run a second detection session.
            other.activate()
            NSApp.terminate(nil)
            return
        }
        isPrimaryInstance = true
        let model = AppModel.shared
        let firstLaunch = !model.settings.hasLaunchedBefore
        model.start()
        if firstLaunch || model.settings.openDashboardAtLaunch {
            model.openWindow(.dashboard)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Opening the app again from Finder or Spotlight shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppModel.shared.openWindow(nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if isPrimaryInstance { AppModel.shared.shutdown() }
    }

    private func otherRunningInstance() -> NSRunningApplication? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        let me = NSRunningApplication.current
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
            guard $0.processIdentifier != me.processIdentifier, !$0.isTerminated else { return false }
            // If two start together, only the later one quits.
            let theirs = $0.launchDate ?? .distantPast
            let mine = me.launchDate ?? .distantFuture
            return theirs < mine || (theirs == mine && $0.processIdentifier < me.processIdentifier)
        }
    }
}
