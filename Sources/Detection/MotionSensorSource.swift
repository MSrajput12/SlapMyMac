import Foundation
import IOKit
import IOKit.hid

enum SensorError: Error, CustomNSError {
    case notFound
    case openFailed(Int32)

    static var errorDomain: String { "SlapMyMac.MotionSensor" }

    var errorCode: Int {
        switch self {
        case .notFound: return 1
        case .openFailed(let code): return Int(code)
        }
    }
}

/// Core Foundation calls this on the main run loop, where the device is scheduled.
private let motionReportCallback: IOHIDReportCallback = { context, _, _, _, _, report, length in
    guard let context, length == MotionSensorSource.reportLength else { return }
    func axis(_ offset: Int) -> Double {
        var raw: UInt32 = 0
        for i in 0..<4 { raw |= UInt32(report[offset + i]) << (8 * i) }
        return Double(Int32(bitPattern: raw)) / 65536.0
    }
    let x = axis(6), y = axis(10), z = axis(14)
    let source = Unmanaged<MotionSensorSource>.fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated {
        source.receive(x: x, y: y, z: z)
    }
}

/// Reads the built-in accelerometer of Apple silicon MacBooks.
///
/// This uses an UNDOCUMENTED interface (`AppleSPUHIDDevice`). A macOS update may
/// break it, which is why the microphone method remains available.
@MainActor
final class MotionSensorSource: DetectionSource {
    nonisolated static let reportLength = 22
    private static let bufferSize = 4096

    var onCandidate: ((ImpactCandidate) -> Void)?
    var onInterrupted: (() -> Void)?
    /// Strongest movement in the last 50 ms, in g.
    var onLevel: ((_ peakG: Double) -> Void)?

    private(set) var lastDataTime: TimeInterval?
    private var device: IOHIDDevice?
    private var detector = MotionTapDetector()
    private var restore: [(io_service_t, String, Any)] = []
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: MotionSensorSource.bufferSize)
    private let clock: () -> TimeInterval

    private var baseline: (x: Double, y: Double, z: Double)?
    private var levelPeak = 0.0
    private var levelTime = 0.0

    init(clock: @escaping () -> TimeInterval) {
        self.clock = clock
    }

    var isRunning: Bool { device != nil }

    nonisolated static var isPresent: Bool {
        guard let service = findAccelerometer() else { return false }
        IOObjectRelease(service)
        return true
    }

    func start(settings: DetectionSettings) throws {
        stop()
        guard let service = Self.findAccelerometer() else { throw SensorError.notFound }
        defer { IOObjectRelease(service) }
        wakeDrivers()
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service) else {
            restoreDrivers()
            throw SensorError.notFound
        }
        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            restoreDrivers()
            throw SensorError.openFailed(result)
        }
        detector = MotionTapDetector(settings: settings)
        baseline = nil
        levelPeak = 0
        IOHIDDeviceRegisterInputReportCallback(
            device, buffer, Self.bufferSize, motionReportCallback,
            Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.device = device
    }

    func update(settings: DetectionSettings) {
        detector.settings = settings
    }

    func stop() {
        if let device {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            restoreDrivers()
        }
        device = nil
        lastDataTime = nil
    }

    fileprivate func receive(x: Double, y: Double, z: Double) {
        guard device != nil else { return }
        let now = clock()
        lastDataTime = now
        reportLevel(x: x, y: y, z: z, now: now)
        if let candidate = detector.process(x: x, y: y, z: z, time: now) {
            onCandidate?(candidate)
        }
    }

    private func reportLevel(x: Double, y: Double, z: Double, now: Double) {
        var base = baseline ?? (x, y, z)
        let dx = x - base.x, dy = y - base.y, dz = z - base.z
        base.x += dx * 0.02
        base.y += dy * 0.02
        base.z += dz * 0.02
        baseline = base
        levelPeak = max(levelPeak, (dx * dx + dy * dy + dz * dz).squareRoot())
        if now - levelTime >= 0.05 {
            onLevel?(levelPeak)
            levelPeak = 0
            levelTime = now
        }
    }

    // MARK: - IOKit

    private nonisolated static func services(_ name: String) -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator)
                == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [io_service_t] = []
        while case let service = IOIteratorNext(iterator), service != 0 { result.append(service) }
        return result
    }

    private nonisolated static func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }

    /// The caller releases the returned service.
    private nonisolated static func findAccelerometer() -> io_service_t? {
        var found: io_service_t?
        for service in services("AppleSPUHIDDevice") {
            if found == nil,
               (property(service, "PrimaryUsagePage") as? Int) == 0xFF00,
               (property(service, "PrimaryUsage") as? Int) == 3 {
                found = service
            } else {
                IOObjectRelease(service)
            }
        }
        return found
    }

    /// Asks the sensor drivers to report, remembering their previous values.
    private func wakeDrivers() {
        let wanted = [("SensorPropertyReportingState", 1), ("SensorPropertyPowerState", 1),
                      ("ReportInterval", 1000)]
        for driver in Self.services("AppleSPUHIDDriver") {
            for (key, value) in wanted {
                if let old = Self.property(driver, key) {
                    IOObjectRetain(driver)
                    restore.append((driver, key, old))
                }
                _ = IORegistryEntrySetCFProperty(driver, key as CFString, NSNumber(value: value))
            }
            IOObjectRelease(driver)
        }
    }

    private func restoreDrivers() {
        for (driver, key, value) in restore {
            _ = IORegistryEntrySetCFProperty(driver, key as CFString, value as CFTypeRef)
            IOObjectRelease(driver)
        }
        restore = []
    }
}
