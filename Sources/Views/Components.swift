import AppKit
import SwiftUI

enum StatusStyle {
    static func nsColor(for status: MonitoringStatus) -> NSColor {
        switch status {
        case .active: return .systemGreen
        case .off, .methodDisabled: return .systemGray
        case .paused, .suspended, .retrying, .needsPermission: return .systemOrange
        case .permissionDenied, .failed: return .systemRed
        }
    }

    static func color(for status: MonitoringStatus) -> Color {
        Color(nsColor: nsColor(for: status))
    }
}

struct StatusDot: View {
    let status: MonitoringStatus

    var body: some View {
        Circle()
            .fill(StatusStyle.color(for: status))
            .frame(width: 10, height: 10)
            .animation(.easeInOut(duration: 0.25), value: status)
            .accessibilityHidden(true)
    }
}

struct Page<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.bold())
                    Text(subtitle).foregroundStyle(.secondary)
                }
                content
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

struct Card<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

struct ValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).foregroundStyle(.secondary)
                .frame(width: 170, alignment: .leading)
            Text(value).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Explains what blocks detection and offers the matching fix.
struct DetectionProblemCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if !model.settings.detectionEnabled {
            Card("Set up tap detection") {
                Picker("Method", selection: model.methodBinding) {
                    ForEach(DetectionMethod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(MethodText.explanation(model.settings.method, sensorPresent: model.sensorPresent))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Enable Tap Detection") { model.enableDetection() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.settings.method == .sensor && !model.sensorPresent)
            }
        } else if model.monitoring.status == .permissionDenied {
            Card("Microphone access is off") {
                Text("Allow Slap My Mac in System Settings › Privacy & Security › Microphone. Detection resumes automatically; macOS may ask you to reopen the app.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Microphone Settings") { model.openMicrophoneSettings() }
            }
        } else if model.monitoring.status == .failed {
            Card("Detection could not be started") {
                if model.settings.method == .sensor {
                    Text("The motion sensor did not respond. Retry, or switch to the microphone on the Detection screen. The Diagnostics screen shows the error code.")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Check the input device in System Settings › Sound, then try again.")
                }
                Button("Retry") { model.monitoring.retryNow() }
            }
        }
    }
}

enum MethodText {
    static func explanation(_ method: DetectionMethod, sensorPresent: Bool) -> String {
        switch method {
        case .sensor:
            return sensorPresent
                ? "Feels the jolt of a tap with the MacBook's accelerometer. Sounds do not trigger it. It relies on an undocumented Apple interface, so a macOS update could stop it working."
                : "No motion sensor was found on this Mac. Choose the microphone."
        case .microphone:
            return "Listens for the thud of a tap. Sound is analysed on this Mac and never recorded or sent. macOS shows its microphone indicator while monitoring."
        }
    }
}

/// Sensitivity, cooldown and mode, shared by Detection and Settings.
struct CoreDetectionControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let detection = model.settings.detection
        LabeledSlider(
            title: "Sensitivity", value: model.detectionBinding(\.sensitivity),
            range: DetectionSettings.sensitivityRange,
            display: "\(Int((detection.sensitivity * 100).rounded()))%",
            help: model.settings.method == .sensor
                ? String(format: "A tap must move the Mac by at least %.3f g. Higher is more sensitive.", model.sensitivityThresholdG)
                : "Higher reacts to hits that are closer to the level of the room.")
        LabeledSlider(
            title: "Cooldown", value: model.detectionBinding(\.cooldown),
            range: DetectionSettings.cooldownRange,
            display: String(format: "%.1f s", detection.cooldown),
            help: "Minimum time between two triggered playbacks.")
        if model.settings.method == .microphone {
            VStack(alignment: .leading, spacing: 4) {
                Picker("Detection mode", selection: model.detectionBinding(\.mode)) {
                    ForEach(DetectionMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(detection.mode.explanation).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let display: String
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(display).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(display)
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WaveformView: View {
    let bars: [Float]
    let progress: Double

    var body: some View {
        Canvas { [bars, progress] context, size in
            guard !bars.isEmpty else { return }
            let step = size.width / CGFloat(bars.count)
            for (index, bar) in bars.enumerated() {
                let height = max(2, CGFloat(bar) * size.height)
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2,
                                  width: max(1, step - 1.5), height: height)
                let played = Double(index) / Double(bars.count) < progress
                context.fill(Path(roundedRect: rect, cornerRadius: 1),
                             with: .color(played ? Color.accentColor : Color.secondary.opacity(0.4)))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Waveform")
        .accessibilityValue("\(Int(progress * 100)) percent played")
    }
}

/// Appears at the bottom of the window while audio is loaded.
struct PlaybackBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlaybackEngine

    var body: some View {
        if let id = player.playingID, let item = model.library.item(id) {
            Divider()
            HStack(spacing: 12) {
                Button {
                    player.isPaused ? player.resume() : player.pause()
                } label: {
                    Image(systemName: player.isPaused ? "play.fill" : "pause.fill").frame(width: 18)
                }
                .accessibilityLabel(player.isPaused ? "Resume" : "Pause")
                Button {
                    model.coordinator.stop()
                } label: {
                    Image(systemName: "stop.fill").frame(width: 18)
                }
                .accessibilityLabel("Stop")
                Text(item.title).lineLimit(1)
                ProgressView(value: player.progress)
                Text(item.formattedDuration).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}
