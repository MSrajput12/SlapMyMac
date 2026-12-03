import Foundation
import ServiceManagement

/// Launch at Login through `SMAppService`. macOS owns the setting; the user can
/// change it at any time in System Settings, so it is always read back.
@MainActor
final class LoginItemManager {
    enum State: Equatable {
        case enabled, disabled, requiresApproval

        var description: String {
            switch self {
            case .enabled: return "Enabled"
            case .disabled: return "Not enabled"
            case .requiresApproval: return "Needs approval in System Settings"
            }
        }
    }

    var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered, .notFound: return .disabled
        @unknown default: return .disabled
        }
    }

    var isInApplicationsFolder: Bool {
        Bundle.main.bundleURL.path.contains("/Applications/")
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if state != .enabled { try SMAppService.mainApp.register() }
        } else if state != .disabled {
            try SMAppService.mainApp.unregister()
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
