import AppKit

/// Translates workspace notifications into lifecycle events.
@MainActor
final class SleepWakeManager {
    enum Event: String, CaseIterable, Sendable {
        case willSleep, didWake, displayDidSleep, displayDidWake, sessionResigned, sessionBecameActive

        var notification: Notification.Name {
            switch self {
            case .willSleep: return NSWorkspace.willSleepNotification
            case .didWake: return NSWorkspace.didWakeNotification
            case .displayDidSleep: return NSWorkspace.screensDidSleepNotification
            case .displayDidWake: return NSWorkspace.screensDidWakeNotification
            case .sessionResigned: return NSWorkspace.sessionDidResignActiveNotification
            case .sessionBecameActive: return NSWorkspace.sessionDidBecomeActiveNotification
            }
        }
    }

    var onEvent: ((Event) -> Void)?
    private var observers: [NSObjectProtocol] = []

    var isRunning: Bool { !observers.isEmpty }

    /// Safe to call repeatedly: observers are only registered once.
    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers = Event.allCases.map { event in
            center.addObserver(forName: event.notification, object: nil, queue: .main) { [weak self] _ in
                // Delivered synchronously on the main queue, so work completes before sleep.
                MainActor.assumeIsolated {
                    self?.onEvent?(event)
                }
            }
        }
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers = []
    }
}
