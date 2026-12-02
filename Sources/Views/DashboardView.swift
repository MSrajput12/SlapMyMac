import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Page(title: "Dashboard", subtitle: "Tap your Mac, hear your voice.") {
            HStack(spacing: 14) {
                Image("Logo").resizable().scaledToFit().frame(width: 72, height: 72)
                    .accessibilityLabel("Slap My Mac logo")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Slap My Mac").font(.title.bold())
                    HStack(spacing: 6) {
                        StatusDot(status: model.monitoring.status)
                        Text(model.statusTitle)
                    }
                }
                Spacer()
                Toggle("Monitoring", isOn: Binding(
                    get: { model.isMonitoringOn },
                    set: { model.setMonitoring($0) }))
                    .toggleStyle(.switch)
            }

            DetectionProblemCard(model: model)

            Card("Detection") {
                ValueRow(label: "Method", value: model.settings.detectionEnabled ? model.settings.method.longTitle : "Not enabled")
                if model.settings.method == .microphone {
                    ValueRow(label: "Mode", value: model.settings.detection.mode.title)
                }
                ValueRow(label: "Detections", value: "\(model.settings.detectionCount)")
                ValueRow(label: "Last detected event", value: lastEvent)
                if model.isMonitoringOn {
                    Button(model.monitoring.isPaused ? "Resume Detection" : "Pause Detection") {
                        model.monitoring.isPaused ? model.monitoring.resume() : model.monitoring.pause()
                    }
                }
            }

            Card("Active voice") {
                if let voice = model.library.activeItem {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading) {
                            Text(voice.title).font(.title3).lineLimit(1)
                            Text("\(voice.format) · \(voice.formattedDuration)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Play") { model.playActiveVoice() }
                    }
                } else {
                    Text(model.library.items.isEmpty
                         ? "Import audio, then select one voice to play when you tap your Mac."
                         : "No voice is selected. Choose one in the Audio Library.")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Open Audio Library") { model.section = .library }
                    Spacer()
                    Text("\(model.library.items.count) audio file\(model.library.items.count == 1 ? "" : "s")")
                        .foregroundStyle(.secondary)
                }
            }

            Card("Quick test") {
                Text("Sends a synthetic tap through the detector and the same playback engine as a real tap. It does not test your sensor or microphone.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Test Trigger") { model.monitoring.simulateImpact() }
                        .buttonStyle(.borderedProminent)
                    Button("Settings") { model.section = .settings }
                    Spacer()
                    if let result = model.monitoring.lastDisposition {
                        Text(result.description).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var lastEvent: String {
        guard let last = model.settings.lastDetection else { return "None yet" }
        let time = last.date.formatted(date: .abbreviated, time: .standard)
        let strength = last.peakG.map { String(format: "%.3f g", $0) }
            ?? "peak \(Int(last.peakDB.rounded())) dB"
        return "\(time) · \(strength) · \(last.note)"
    }
}
