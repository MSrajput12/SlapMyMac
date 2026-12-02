import SwiftUI

struct DetectionView: View {
    @ObservedObject var model: AppModel

    private var monitoring: MonitoringService { model.monitoring }
    private var enabled: Bool { model.settings.detectionEnabled }

    var body: some View {
        Page(title: "Detection", subtitle: "Tune what counts as a tap on your Mac.") {
            DetectionProblemCard(model: model)

            Card("Method") {
                Picker("Detect taps with", selection: model.methodBinding) {
                    ForEach(DetectionMethod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                ValueRow(label: "Active method", value: enabled ? model.settings.method.longTitle : "None")
                ValueRow(label: "Monitoring status", value: model.statusTitle)
                if model.settings.method == .microphone {
                    ValueRow(label: "Microphone permission", value: model.permissionTitle)
                    ValueRow(label: "Input device", value: SystemInfo.inputDeviceName ?? "None found")
                }
                Toggle("Tap detection enabled", isOn: Binding(
                    get: { enabled },
                    set: { model.monitoring.setDetectionEnabled($0) }))
                Text(MethodText.explanation(model.settings.method, sensorPresent: model.sensorPresent))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Card("Tuning") {
                CoreDetectionControls(model: model)
                if model.settings.method == .microphone {
                    LabeledSlider(
                        title: "Trigger threshold", value: model.detectionBinding(\.thresholdDB),
                        range: DetectionSettings.thresholdRange,
                        display: "\(Int(model.settings.detection.thresholdDB.rounded())) dB",
                        help: "Quietest peak that can trigger. Values nearer 0 need a harder hit.")
                }
                Toggle(model.settings.method == .sensor
                       ? "Reduce false triggers (ignore lifting and carrying)"
                       : "Reduce false triggers (reject lingering and high-pitched sounds)",
                       isOn: model.detectionBinding(\.falseTriggerReduction))
                Toggle("Ignore hits while typing or clicking",
                       isOn: model.detectionBinding(\.ignoreWhileTyping))
                Toggle("Pause detection while the display sleeps", isOn: Binding(
                    get: { model.settings.pauseWhenDisplaySleeps },
                    set: { value in
                        model.settingsManager.update { $0.pauseWhenDisplaySleeps = value }
                        if !value { model.monitoring.displayDidWake() }
                    }))
                Button("Restore Defaults") {
                    model.settingsManager.resetDetectionDefaults()
                    model.monitoring.settingsDidChange()
                }
            }

            Card("Detection test") {
                Toggle("Listening test: show detections without playing audio", isOn: Binding(
                    get: { monitoring.isListeningTest },
                    set: { monitoring.setListeningTest($0) }))
                    .disabled(!enabled || monitoring.calibration != nil)
                if model.settings.method == .sensor {
                    MotionLevelView(meter: model.levelMeter, thresholdG: model.sensitivityThresholdG)
                } else {
                    LevelView(meter: model.levelMeter, thresholdDB: model.settings.detection.thresholdDB)
                }
                ValueRow(label: "Last result", value: monitoring.lastDisposition?.description ?? "Nothing detected yet")
                if let hit = monitoring.lastCandidate {
                    ValueRow(label: "Measurements", value: measurements(hit))
                }
                ValueRow(label: "Detections", value: "\(model.settings.detectionCount)")
                ValueRow(label: "Rejected this session", value: "\(monitoring.rejectedCount)")
                HStack {
                    Button("Test Trigger") { monitoring.simulateImpact() }
                    Button("Reset Counters") { monitoring.resetStatistics() }
                }
            }

            calibrationCard
        }
        .onDisappear {
            monitoring.setListeningTest(false)
            monitoring.cancelCalibration()
        }
    }

    private func measurements(_ hit: ImpactCandidate) -> String {
        if let force = hit.peakG {
            return String(format: "Strength %.3f g", force)
        }
        return String(format: "Peak %.0f dB · %.0f dB above room · decay %.0f dB · low-pitch share %.0f%%",
                      hit.peakDB, hit.riseDB, hit.decayDB, hit.lowBandRatio * 100)
    }

    private var calibrationCard: some View {
        Card("Calibration") {
            if let session = monitoring.calibration {
                if let result = session.recommendation() {
                    Text("Suggested sensitivity: \(Int((result.sensitivity * 100).rounded()))%")
                    if let threshold = result.thresholdDB {
                        Text("Suggested threshold: \(Int(threshold.rounded())) dB")
                    }
                    HStack {
                        Button("Apply") { monitoring.applyCalibration() }
                            .buttonStyle(.borderedProminent)
                        Button("Start Over") { monitoring.startCalibration() }
                        Button("Cancel") { monitoring.cancelCalibration() }
                    }
                } else if monitoring.status == .active {
                    Text("Tap the palm rest firmly but gently, pausing between taps. Do not hit the screen.")
                    ProgressView(value: Double(session.samples.count),
                                 total: Double(CalibrationSession.requiredSamples))
                    Text("\(session.samples.count) of \(CalibrationSession.requiredSamples) taps recorded")
                        .monospacedDigit()
                    Button("Cancel") { monitoring.cancelCalibration() }
                } else {
                    Text("Waiting for detection: \(model.statusTitle)")
                    Button("Cancel") { monitoring.cancelCalibration() }
                }
            } else {
                Text("Record \(CalibrationSession.requiredSamples) of your normal taps to get suggested settings. Keep the Mac on a table. No audio plays during calibration.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Start Calibration") {
                    monitoring.setListeningTest(false)
                    monitoring.startCalibration()
                }
                .disabled(!enabled)
            }
        }
    }
}

struct LevelView: View {
    @ObservedObject var meter: LevelMeter
    let thresholdDB: Double

    private func fraction(_ db: Double) -> CGFloat {
        CGFloat(min(max((db + 60) / 60, 0), 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(meter.peakDB >= thresholdDB ? Color.accentColor : Color.secondary)
                        .frame(width: area.size.width * fraction(meter.peakDB))
                    Rectangle().fill(Color.primary)
                        .frame(width: 2)
                        .offset(x: area.size.width * fraction(thresholdDB))
                }
            }
            .frame(height: 10)
            .animation(.linear(duration: 0.08), value: meter.peakDB)
            Text(meter.peakDB <= -60
                 ? "Input level: silent. Line marks the trigger threshold."
                 : "Input peak \(Int(meter.peakDB.rounded())) dB · room \(Int(meter.noiseFloorDB.rounded())) dB · line marks the threshold")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MotionLevelView: View {
    @ObservedObject var meter: LevelMeter
    let thresholdG: Double

    /// Logarithmic scale from 0.002 g to 0.5 g.
    private func fraction(_ g: Double) -> CGFloat {
        CGFloat(min(max(log(max(g, 0.002) / 0.002) / log(250), 0), 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(meter.peakG >= thresholdG ? Color.accentColor : Color.secondary)
                        .frame(width: area.size.width * fraction(meter.peakG))
                    Rectangle().fill(Color.primary)
                        .frame(width: 2)
                        .offset(x: area.size.width * fraction(thresholdG))
                }
            }
            .frame(height: 10)
            .animation(.linear(duration: 0.08), value: meter.peakG)
            Text(String(format: "Movement %.3f g · a tap needs %.3f g (line)", meter.peakG, thresholdG))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
