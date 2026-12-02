import AppKit
import SwiftUI

/// The menu bar icon, with a status indicator.
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(nsImage: image)
            .accessibilityLabel("Slap My Mac: \(model.statusTitle)")
    }

    private var image: NSImage {
        let status = model.monitoring.status
        if model.settings.menuBarIcon == .symbol {
            let name = status.isHealthy ? "MenuBarSymbolActive" : "MenuBarSymbolInactive"
            let symbol = (NSImage(named: name)?.copy() as? NSImage) ?? NSImage()
            symbol.isTemplate = true
            return symbol
        }
        // The supplied logo, unaltered, with a small coloured status dot beside it.
        let color = StatusStyle.nsColor(for: status)
        let composed = NSImage(size: NSSize(width: 25, height: 18), flipped: false) { _ in
            NSImage(named: "MenuBarLogo")?.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 19, y: 1, width: 6, height: 6)).fill()
            return true
        }
        composed.isTemplate = false
        return composed
    }
}

struct MenuBarContent: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlaybackEngine

    var body: some View {
        Text("\(model.monitoring.status.isHealthy ? "●" : "○") \(model.statusTitle)")
        Text("Voice: \(model.library.activeItem?.title ?? "None selected")")

        Divider()

        Toggle("Monitoring", isOn: Binding(
            get: { model.isMonitoringOn },
            set: { model.setMonitoring($0) }))
        Button("Start Monitoring") { model.setMonitoring(true) }
            .disabled(model.isMonitoringOn && model.settings.detectionEnabled)
        Button("Stop Monitoring") { model.setMonitoring(false) }
            .disabled(!model.isMonitoringOn)
        Button("Pause Detection") { model.monitoring.pause() }
            .disabled(!model.isMonitoringOn || model.monitoring.isPaused)
        Button("Resume Detection") { model.monitoring.resume() }
            .disabled(!model.monitoring.isPaused)
        if !model.settings.detectionEnabled {
            Button("Set Up Tap Detection…") { model.openWindow(.detection) }
        }

        Divider()

        Button("Play Selected Voice") { model.playActiveVoice() }
            .disabled(model.library.activeItem == nil)
        Button("Stop Playback") { model.coordinator.stop() }
            .disabled(player.playingID == nil)

        Divider()

        Button("Open Main Window") { model.openWindow(nil) }
        Button("Open Dashboard") { model.openWindow(.dashboard) }
        Button("Open Audio Library") { model.openWindow(.library) }
        Button("Settings…") { model.openWindow(.settings) }
            .keyboardShortcut(",")

        Divider()

        Button("Quit Slap My Mac") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
