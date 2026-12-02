import AVFoundation

enum SystemInfo {
    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }

    static var modelIdentifier: String { sysctlString("hw.model") ?? "Unknown" }
    static var chip: String { sysctlString("machdep.cpu.brand_string") ?? "Unknown" }
    static var osVersion: String { ProcessInfo.processInfo.operatingSystemVersionString }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The device name can contain the owner's name, so it is shown on screen only.
    static var inputDeviceName: String? {
        AVCaptureDevice.default(for: .audio)?.localizedName
    }

    static var compatibilitySummary: String {
        if MotionSensorSource.isPresent { return "Motion sensor found. Calibrate to tune detection." }
        if inputDeviceName != nil { return "No motion sensor found. Microphone detection is available." }
        return "No motion sensor or audio input found."
    }
}
