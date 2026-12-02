import Foundation

public enum AppearancePreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum MenuBarIconStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case logo, symbol
    public var id: String { rawValue }
    public var title: String { self == .logo ? "Slap My Mac logo" : "Monochrome symbol" }
}

public enum DetectionMethod: String, Codable, CaseIterable, Sendable, Identifiable {
    case sensor, microphone
    public var id: String { rawValue }
    public var title: String { self == .sensor ? "Motion sensor" : "Microphone" }
    public var longTitle: String {
        self == .sensor ? "Motion sensor (experimental)" : "Microphone impact detection (acoustic)"
    }
}

public struct DetectionRecord: Codable, Equatable, Sendable {
    public var date: Date
    public var peakDB: Double
    public var riseDB: Double
    public var note: String
    /// Set for motion sensor detections.
    public var peakG: Double?

    public init(date: Date, peakDB: Double, riseDB: Double, note: String, peakG: Double? = nil) {
        self.peakG = peakG
        self.date = date
        self.peakDB = peakDB
        self.riseDB = riseDB
        self.note = note
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var detection: DetectionSettings
    public var volume: Double
    /// The user's Monitoring ON/OFF choice.
    public var monitoringEnabled: Bool
    /// When on, the saved ON/OFF choice is resumed at launch. When off,
    /// Slap My Mac always launches with monitoring off.
    public var startMonitoringAutomatically: Bool
    /// Opt-in for tap detection.
    public var detectionEnabled: Bool
    public var method: DetectionMethod
    /// What the user last asked for. The system's login item state is authoritative.
    public var launchAtLoginRequested: Bool
    /// Releases the microphone while the display sleeps.
    public var pauseWhenDisplaySleeps: Bool
    public var openDashboardAtLaunch: Bool
    public var appearance: AppearancePreference
    public var menuBarIcon: MenuBarIconStyle
    public var hasLaunchedBefore: Bool
    public var detectionCount: Int
    public var lastDetection: DetectionRecord?

    public init() {
        detection = .default
        volume = 0.8
        monitoringEnabled = true
        startMonitoringAutomatically = true
        detectionEnabled = false
        method = .sensor
        launchAtLoginRequested = false
        pauseWhenDisplaySleeps = true
        openDashboardAtLaunch = false
        appearance = .system
        menuBarIcon = .logo
        hasLaunchedBefore = false
        detectionCount = 0
        lastDetection = nil
    }

    private enum CodingKeys: String, CodingKey {
        case detection, volume, monitoringEnabled, startMonitoringAutomatically
        case detectionEnabled = "microphoneDetectionEnabled"
        case method, launchAtLoginRequested, pauseWhenDisplaySleeps
        case openDashboardAtLaunch, appearance, menuBarIcon, hasLaunchedBefore
        case detectionCount, lastDetection
    }

    /// Tolerant decoding: a missing or invalid field falls back to its default
    /// without discarding the rest of the saved settings.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decode(T.self, forKey: key)) ?? fallback
        }
        detection = read(.detection, detection)
        volume = DetectionSettings.clamp(read(.volume, volume), to: 0...1, fallback: 0.8)
        monitoringEnabled = read(.monitoringEnabled, monitoringEnabled)
        startMonitoringAutomatically = read(.startMonitoringAutomatically, startMonitoringAutomatically)
        detectionEnabled = read(.detectionEnabled, detectionEnabled)
        method = read(.method, method)
        launchAtLoginRequested = read(.launchAtLoginRequested, launchAtLoginRequested)
        pauseWhenDisplaySleeps = read(.pauseWhenDisplaySleeps, pauseWhenDisplaySleeps)
        openDashboardAtLaunch = read(.openDashboardAtLaunch, openDashboardAtLaunch)
        appearance = read(.appearance, appearance)
        menuBarIcon = read(.menuBarIcon, menuBarIcon)
        hasLaunchedBefore = read(.hasLaunchedBefore, hasLaunchedBefore)
        detectionCount = max(0, read(.detectionCount, detectionCount))
        lastDetection = try? c.decode(DetectionRecord.self, forKey: .lastDetection)
    }
}
