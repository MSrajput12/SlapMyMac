import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Page(title: "Settings", subtitle: "Changes are saved immediately.") {
            Card("General") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { model.loginState != .disabled },
                    set: { model.setLaunchAtLogin($0) }))
                ValueRow(label: "Login item status", value: model.loginState.description)
                if model.loginState == .requiresApproval {
                    Button("Open Login Items Settings") { model.loginItem.openSystemSettings() }
                } else if model.settings.launchAtLoginRequested && model.loginState == .disabled {
                    Text("Launch at Login was turned off outside Slap My Mac.").font(.caption).foregroundStyle(.orange)
                }
                if !model.loginItem.isInApplicationsFolder {
                    Text("Move Slap My Mac to the Applications folder before enabling this.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Toggle("Start Monitoring Automatically", isOn: model.binding(\.startMonitoringAutomatically))
                Text("On: monitoring resumes at launch unless you switched it off. Off: Slap My Mac always launches with monitoring off.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Open the main window at launch", isOn: model.binding(\.openDashboardAtLaunch))
                Picker("Appearance", selection: Binding(
                    get: { model.settings.appearance },
                    set: { model.setAppearance($0) })) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Menu bar icon", selection: model.binding(\.menuBarIcon)) {
                    ForEach(MenuBarIconStyle.allCases) { Text($0.title).tag($0) }
                }
            }

            Card("Detection") {
                CoreDetectionControls(model: model)
                Button("More Detection Options") { model.section = .detection }
            }

            Card("Audio") {
                LabeledSlider(
                    title: "Playback volume", value: model.binding(\.volume), range: 0...1,
                    display: "\(Int((model.settings.volume * 100).rounded()))%",
                    help: "Relative to the Mac's output volume.")
                HStack {
                    Button("Sound Test") { model.playActiveVoice() }
                        .disabled(model.library.activeItem == nil)
                    Button("Stop") { model.coordinator.stop() }
                    Text(model.library.activeItem?.title ?? "Select a voice in the Audio Library first.")
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }

            Card("Status") {
                ValueRow(label: "Sleep/wake recovery", value: model.monitoring.lastRecovery ?? "No sleep since launch")
                ValueRow(label: "Detection method", value: model.settings.method.longTitle)
                if model.settings.method == .microphone {
                    ValueRow(label: "Microphone permission", value: model.permissionTitle)
                    Button("Open Microphone Settings") { model.openMicrophoneSettings() }
                }
            }
        }
    }
}
