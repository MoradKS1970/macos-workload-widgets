import Foundation
import ServiceManagement
import WorkloadKit

/// Installs the root collector with SMAppService. Registering needs an admin's approval once, in
/// System Settings > General > Login Items & Extensions ("Allow in the Background").
enum DaemonManager {
    static var service: SMAppService {
        SMAppService.daemon(plistName: WorkloadConstants.collectorPlistName)
    }

    static var status: SMAppService.Status { service.status }

    static var statusText: String {
        switch status {
        case .notRegistered: return "Not installed"
        case .enabled: return "Installed"
        case .requiresApproval: return "Waiting for approval in System Settings"
        case .notFound: return "Not found in the app bundle"
        @unknown default: return "Unknown"
        }
    }

    static func register() throws {
        try service.register()
    }

    static func unregister() async throws {
        try await service.unregister()
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // The menu bar app itself, so it starts at login and keeps the widgets fed.
    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Launch at login change failed: \(error)")
            }
        }
    }
}
