import AVFoundation
import CoreGraphics

@MainActor
final class SystemMicrophonePermission: MicrophonePermissionProviding {
    var status: MicrophonePermission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        @unknown default: return .denied
        }
    }

    func request(_ completion: @escaping @MainActor () -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            Task { @MainActor in completion() }
        }
    }
}

/// Reports only how long ago input happened, never which keys or where.
@MainActor
final class SystemInputActivity: InputActivityProviding {
    private let eventTypes: [CGEventType] = [
        .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
    ]

    func secondsSinceLastInput() -> TimeInterval {
        eventTypes
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? .greatestFiniteMagnitude
    }
}
