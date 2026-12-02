import AppKit
import SwiftUI

/// Creates the main window on demand and releases it when closed, so that no
/// interface work happens while Slap My Mac runs only in the menu bar.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    var onClose: (() -> Void)?

    var isVisible: Bool { window != nil }

    func show(model: AppModel) {
        if window == nil {
            let hosting = NSHostingController(rootView: MainView(model: model))
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "Slap My Mac"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 960, height: 660))
            window.contentMinSize = NSSize(width: 780, height: 540)
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("SlapMyMacMainWindow")
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // A menu bar app is not always activated immediately; make sure the window shows.
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
        onClose?()
    }
}
