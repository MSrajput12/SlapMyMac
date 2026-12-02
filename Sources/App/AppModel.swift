import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, library, detection, settings, diagnostics, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .library: return "Audio Library"
        case .detection: return "Detection"
        case .settings: return "Settings"
        case .diagnostics: return "Diagnostics"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .library: return "music.note.list"
        case .detection: return "waveform"
        case .settings: return "gearshape"
        case .diagnostics: return "stethoscope"
        case .about: return "info.circle"
        }
    }
}

/// Live input level, kept apart so that it only redraws the meter.
@MainActor
final class LevelMeter: ObservableObject {
    @Published private(set) var peakDB = ImpactDetector.silenceDB
    @Published private(set) var noiseFloorDB = ImpactDetector.silenceDB

    /// Latest movement from the motion sensor, in g.
    @Published private(set) var peakG = 0.0

    func update(peakG: Double) {
        self.peakG = peakG
    }

    func update(peakDB: Double, noiseFloorDB: Double) {
        self.peakDB = peakDB
        self.noiseFloorDB = noiseFloorDB
    }

    func reset() {
        update(peakDB: ImpactDetector.silenceDB, noiseFloorDB: ImpactDetector.silenceDB)
        update(peakG: 0)
    }
}

struct UserAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

private final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URL] = []

    func add(_ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(url)
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

/// Connects the services to the interface. Views read state through this object.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let settingsManager: SettingsManager
    let diagnostics: DiagnosticsManager
    let library: AudioLibraryManager
    let player = AudioPlaybackEngine()
    let coordinator: TriggerCoordinator
    let microphone: MicrophoneDetectionSource
    let sensor: MotionSensorSource
    let permission = SystemMicrophonePermission()
    let sensorPresent = MotionSensorSource.isPresent
    let monitoring: MonitoringService
    let sleepWake = SleepWakeManager()
    let loginItem = LoginItemManager()
    let levelMeter = LevelMeter()
    private let windowController = MainWindowController()
    private let migratedSettings: Bool
    private let legacyLibrary: URL

    @Published var section: AppSection = .dashboard
    @Published var alert: UserAlert?
    @Published private(set) var pendingImports = 0
    @Published private(set) var libraryError: String?
    @Published private(set) var waveforms: [UUID: [Float]] = [:]
    @Published private(set) var failedWaveforms: Set<UUID> = []
    @Published private(set) var loginState: LoginItemManager.State = .disabled

    private var healthTimer: Timer?
    private var activity: NSObjectProtocol?
    private var loadingWaveforms: Set<UUID> = []
    private var isStarted = false

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Slap My Mac", isDirectory: true)
        let clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

        migratedSettings = LegacyMigration.migrateSettings(
            from: UserDefaults.standard.persistentDomain(forName: LegacyMigration.bundleIdentifier),
            into: UserDefaults.standard)
        legacyLibrary = support.deletingLastPathComponent()
            .appendingPathComponent(LegacyMigration.appName, isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
        settingsManager = SettingsManager(storage: UserDefaults.standard)
        diagnostics = DiagnosticsManager(fileURL: support.appendingPathComponent("diagnostics.json"))
        library = AudioLibraryManager(rootDirectory: support.appendingPathComponent("Library", isDirectory: true))
        coordinator = TriggerCoordinator(
            library: library, player: player, settings: settingsManager,
            diagnostics: diagnostics, clock: clock)
        microphone = MicrophoneDetectionSource(clock: clock)
        sensor = MotionSensorSource(clock: clock)
        let manager = settingsManager
        let method: () -> DetectionMethod = { manager.settings.method }
        monitoring = MonitoringService(
            source: RoutedDetectionSource(sensor: sensor, microphone: microphone, method: method),
            permission: MethodPermission(microphone: permission, method: method),
            scheduler: TaskScheduler(),
            input: SystemInputActivity(), settings: settingsManager,
            coordinator: coordinator, diagnostics: diagnostics, clock: clock)
    }

    var settings: AppSettings { settingsManager.settings }

    var isMonitoringOn: Bool { settings.monitoringEnabled }

    var statusTitle: String {
        if monitoring.status == .active {
            if monitoring.calibration != nil { return "Calibrating (no playback)" }
            if monitoring.isListeningTest { return "Listening Test (no playback)" }
        }
        return monitoring.status.title
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        settingsManager.onChange = { [weak self] in self?.settingsChanged() }
        library.onChange = { [weak self] in self?.objectWillChange.send() }
        diagnostics.onChange = { [weak self] in self?.objectWillChange.send() }
        coordinator.onChange = { [weak self] in self?.objectWillChange.send() }
        monitoring.onChange = { [weak self] in self?.monitoringChanged() }
        microphone.onLevel = { [weak self] peak, floor in
            guard let self, self.windowController.isVisible else { return }
            self.levelMeter.update(peakDB: peak, noiseFloorDB: floor)
        }
        sensor.onLevel = { [weak self] force in
            guard let self, self.windowController.isVisible else { return }
            self.levelMeter.update(peakG: force)
        }
        // A Mac without the sensor starts on the method that can work.
        if !sensorPresent && !settings.detectionEnabled {
            settingsManager.update { $0.method = .microphone }
        }
        player.onDecodeError = { [weak self] error in
            self?.diagnostics.record(error ?? PlaybackError.couldNotStart,
                                     doing: "Decoding audio", category: "playback")
        }
        sleepWake.onEvent = { [weak self] in self?.handle($0) }
        windowController.onClose = { [weak self] in self?.windowClosed() }

        diagnostics.log("Slap My Mac \(SystemInfo.appVersion) started", category: "app")
        if settingsManager.recoveredFromCorruption {
            diagnostics.log("Saved settings were unreadable; defaults restored", level: .warning, category: "settings")
        }
        if migratedSettings {
            diagnostics.log("Settings copied from \(LegacyMigration.appName)", category: "settings")
        }
        loadLibrary()
        warnIfOldAppIsRunning()
        applyAppearance()
        loginState = loginItem.state
        sleepWake.start()
        monitoring.start()
        settingsManager.update { $0.hasLaunchedBefore = true }

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.periodicCheck() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    func shutdown() {
        guard isStarted else { return }
        isStarted = false
        healthTimer?.invalidate()
        healthTimer = nil
        sleepWake.stop()
        monitoring.shutdown()
        player.shutdown()
        endActivity()
        settingsManager.save()
        diagnostics.log("Slap My Mac quit", category: "app")
        diagnostics.flush()
    }

    func loadLibrary() {
        do {
            // Must happen before loading, which creates the new folder.
            if try LegacyMigration.migrateFolder(from: legacyLibrary, to: library.rootDirectory) {
                diagnostics.log("Library copied from \(LegacyMigration.appName)", category: "library")
            }
            try library.load(inspector: AVAudioInspector())
            libraryError = nil
            for warning in library.loadWarnings {
                diagnostics.log(warning, level: .warning, category: "library")
                alert = UserAlert(title: "Audio Library Repaired", message: warning)
            }
        } catch {
            libraryError = "The audio library could not be opened. \(error.localizedDescription)"
            diagnostics.record(error, doing: "Loading the library", category: "library")
        }
    }

    /// Both apps listening at once would play two sounds for one tap.
    private func warnIfOldAppIsRunning() {
        let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: LegacyMigration.bundleIdentifier)
        guard !running.isEmpty else { return }
        alert = UserAlert(
            title: "\(LegacyMigration.appName) Is Still Running",
            message: "Quit the old app from its menu bar icon, or one tap may play two sounds.")
        openWindow(nil)
    }

    private func handle(_ event: SleepWakeManager.Event) {
        switch event {
        case .willSleep:
            coordinator.stop()
            monitoring.systemWillSleep()
            diagnostics.flush()
        case .didWake:
            monitoring.systemDidWake()
            loginState = loginItem.state
        case .displayDidSleep:
            monitoring.displayDidSleep()
        case .displayDidWake:
            monitoring.displayDidWake()
        case .sessionResigned:
            coordinator.stop()
            monitoring.sessionDidResignActive()
        case .sessionBecameActive:
            monitoring.sessionDidBecomeActive()
        }
    }

    private func periodicCheck() {
        monitoring.checkHealth()
        let state = loginItem.state
        if state != loginState { loginState = state }
    }

    private func monitoringChanged() {
        // Keeps App Nap from delaying detection while detection is running.
        // Normal idle sleep is still allowed.
        if monitoring.isSourceRunning {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "Impact detection")
            }
        } else {
            endActivity()
            levelMeter.reset()
        }
        objectWillChange.send()
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func settingsChanged() {
        player.setVolume(Float(settings.volume))
        objectWillChange.send()
    }

    // MARK: - Windows

    func openWindow(_ target: AppSection?) {
        if let target { section = target }
        windowController.show(model: self)
    }

    private func windowClosed() {
        // Interactive tests must not keep detection running or mute playback.
        monitoring.setListeningTest(false)
        monitoring.cancelCalibration()
        levelMeter.reset()
    }

    // MARK: - Monitoring

    func setMonitoring(_ on: Bool) {
        monitoring.setEnabled(on)
        if on && !settings.detectionEnabled {
            openWindow(.detection)
        }
    }

    var sensitivityThresholdG: Double {
        MotionTapDetector.threshold(sensitivity: settings.detection.sensitivity)
    }

    var methodBinding: Binding<DetectionMethod> {
        Binding(get: { self.settings.method }, set: { self.monitoring.setMethod($0) })
    }

    func enableDetection() {
        monitoring.setDetectionEnabled(true)
        monitoring.setEnabled(true)
    }

    func updateDetection(_ change: (inout DetectionSettings) -> Void) {
        settingsManager.update { change(&$0.detection) }
        monitoring.settingsDidChange()
    }

    func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { value in self.settingsManager.update { $0[keyPath: keyPath] = value } })
    }

    func detectionBinding<Value>(_ keyPath: WritableKeyPath<DetectionSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings.detection[keyPath: keyPath] },
            set: { value in self.updateDetection { $0[keyPath: keyPath] = value } })
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Preferences

    func setAppearance(_ preference: AppearancePreference) {
        settingsManager.update { $0.appearance = preference }
        applyAppearance()
    }

    private func applyAppearance() {
        switch settings.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            settingsManager.update { $0.launchAtLoginRequested = enabled }
            diagnostics.log("Launch at Login \(enabled ? "requested" : "turned off")", category: "login")
        } catch {
            diagnostics.record(error, doing: "Changing Launch at Login", category: "login")
            alert = UserAlert(
                title: "Launch at Login Could Not Be Changed",
                message: "\(error.localizedDescription)\n\nMove Slap My Mac to the Applications folder, "
                    + "then try again or add it in System Settings › General › Login Items.")
        }
        loginState = loginItem.state
        if enabled && loginState == .requiresApproval {
            alert = UserAlert(
                title: "Approval Needed",
                message: "Allow Slap My Mac in System Settings › General › Login Items.")
        }
    }

    // MARK: - Playback

    func playActiveVoice() {
        report(coordinator.trigger(.manual))
    }

    func togglePreview(_ item: AudioItem) {
        if player.playingID == item.id {
            coordinator.stop()
        } else {
            report(coordinator.preview(item.id))
        }
    }

    private func report(_ outcome: TriggerOutcome) {
        switch outcome {
        case .failed:
            alert = UserAlert(
                title: "Could Not Play Audio",
                message: "The file may be missing or damaged. Remove it from the library and import it again.")
        case .noActiveVoice:
            alert = UserAlert(title: "No Voice Selected", message: "Choose a voice in the Audio Library.")
        default:
            return
        }
        // Errors from the menu bar would otherwise stay hidden until the window is opened.
        if !windowController.isVisible { openWindow(nil) }
    }

    // MARK: - Library

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Import Audio"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = AudioImporter.supportedExtensions.sorted()
            .compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK { importURLs(panel.urls) }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Import Folder"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK { importURLs(panel.urls) }
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let usable = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !usable.isEmpty else { return false }
        let group = DispatchGroup()
        let collector = URLCollector()
        for provider in usable {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { collector.add(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            Task { @MainActor [weak self] in self?.importURLs(collector.urls) }
        }
        return true
    }

    func importURLs(_ urls: [URL]) {
        guard !urls.isEmpty, libraryError == nil else { return }
        pendingImports += 1
        let importer = AudioImporter(audioDirectory: library.audioDirectory, inspector: AVAudioInspector())
        Task {
            // Copying happens off the main thread so the interface stays responsive.
            let result = await Task.detached(priority: .userInitiated) { importer.run(urls) }.value
            pendingImports -= 1
            finishImport(result)
        }
    }

    private func finishImport(_ result: ImportReport) {
        do {
            try library.add(result.imported)
        } catch {
            result.imported.forEach { try? FileManager.default.removeItem(at: library.url(for: $0)) }
            diagnostics.record(error, doing: "Saving imported audio", category: "library")
            alert = UserAlert(title: "Import Failed", message: error.localizedDescription)
            return
        }
        diagnostics.log("Imported \(result.imported.count), skipped \(result.skipped.count)", category: "library")
        if !result.skipped.isEmpty {
            var lines = result.skipped.prefix(8).map { "• \($0.name): \($0.reason)" }
            if result.skipped.count > 8 { lines.append("…and \(result.skipped.count - 8) more") }
            alert = UserAlert(
                title: "Imported \(result.imported.count), Skipped \(result.skipped.count)",
                message: lines.joined(separator: "\n"))
        }
    }

    func select(_ item: AudioItem) {
        perform("Selecting a voice") { try library.setActive(item.id) }
    }

    func rename(_ item: AudioItem, to title: String) {
        perform("Renaming a voice") { try library.rename(item.id, to: title) }
    }

    func delete(_ item: AudioItem) {
        if player.playingID == item.id { coordinator.stop() }
        perform("Deleting a voice") { try library.delete(item.id) }
        waveforms[item.id] = nil
        failedWaveforms.remove(item.id)
    }

    private func perform(_ action: String, _ work: () throws -> Void) {
        do {
            try work()
        } catch {
            diagnostics.record(error, doing: action, category: "library")
            alert = UserAlert(title: "\(action) Failed", message: error.localizedDescription)
        }
    }

    func loadWaveform(_ item: AudioItem) {
        guard waveforms[item.id] == nil, !failedWaveforms.contains(item.id),
              !loadingWaveforms.contains(item.id) else { return }
        loadingWaveforms.insert(item.id)
        let url = library.url(for: item)
        Task {
            let bars = await Task.detached(priority: .utility) { WaveformLoader.load(url: url) }.value
            loadingWaveforms.remove(item.id)
            if let bars {
                waveforms[item.id] = bars
            } else {
                failedWaveforms.insert(item.id)
            }
        }
    }

    // MARK: - Diagnostics

    var diagnosticRows: [(String, String)] {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        let lastDetection = settings.lastDetection.map { formatter.string(from: $0.date) } ?? "None yet"
        let lastError = diagnostics.lastError.map {
            "\(formatter.string(from: $0.date)): \($0.message)"
        } ?? "None"
        let playback: String
        if player.isPaused {
            playback = "Paused"
        } else if player.isPlaying {
            playback = "Playing"
        } else if coordinator.lastPlaybackError != nil {
            playback = "Last attempt failed"
        } else {
            playback = "Ready"
        }
        return [
            ("Hardware compatibility", SystemInfo.compatibilitySummary),
            ("Mac model", "\(SystemInfo.modelIdentifier), \(SystemInfo.chip)"),
            ("macOS", SystemInfo.osVersion),
            ("Detection method", settings.detectionEnabled ? settings.method.longTitle : "Not enabled"),
            ("Motion sensor", sensorPresent ? "Found (undocumented interface)" : "Not found"),
            ("Detection service", statusTitle),
            ("Microphone permission", permissionTitle),
            ("Audio input", SystemInfo.inputDeviceName == nil ? "None found" : "Available"),
            ("Audio playback", playback),
            ("Sleep/wake recovery", monitoring.lastRecovery ?? "No sleep since launch"),
            ("Login item", loginState.description),
            ("Last detection", lastDetection),
            ("Last error", lastError),
            ("Voices in library", "\(library.items.count)"),
            ("Application version", SystemInfo.appVersion),
        ]
    }

    var permissionTitle: String {
        switch permission.status {
        case .granted: return "Granted"
        case .notDetermined: return "Not requested yet"
        case .denied: return "Denied"
        case .restricted: return "Restricted by system policy"
        }
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.title = "Export Diagnostic Log"
        panel.nameFieldStringValue = "SlapMyMac-diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try diagnostics.report(status: diagnosticRows).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            diagnostics.record(error, doing: "Exporting diagnostics", category: "app")
            alert = UserAlert(title: "Export Failed", message: error.localizedDescription)
        }
    }
}
