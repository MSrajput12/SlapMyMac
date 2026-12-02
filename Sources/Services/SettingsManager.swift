import Foundation

public protocol KeyValueStorage: AnyObject {
    func data(forKey key: String) -> Data?
    func setData(_ data: Data, forKey key: String)
}

extension UserDefaults: KeyValueStorage {
    public func setData(_ data: Data, forKey key: String) {
        set(data, forKey: key)
    }
}

@MainActor
public final class SettingsManager {
    public static let storageKey = "SlapMyMac.settings.v1"

    private let storage: KeyValueStorage
    public private(set) var settings: AppSettings
    /// True when saved data existed but could not be read.
    public private(set) var recoveredFromCorruption = false
    public var onChange: (() -> Void)?

    public init(storage: KeyValueStorage) {
        self.storage = storage
        if let data = storage.data(forKey: Self.storageKey) {
            if let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
                settings = decoded
            } else {
                settings = AppSettings()
                recoveredFromCorruption = true
            }
        } else {
            settings = AppSettings()
        }
    }

    public func update(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        next.detection = next.detection.clamped()
        next.volume = DetectionSettings.clamp(next.volume, to: 0...1, fallback: 0.8)
        guard next != settings else { return }
        settings = next
        save()
        onChange?()
    }

    public func resetDetectionDefaults() {
        update { $0.detection = .default }
    }

    public func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        storage.setData(data, forKey: Self.storageKey)
    }
}
