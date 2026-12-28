import Foundation
import ServiceManagement

enum LoginItem {
    /// Off the main actor, because the system takes about half a second to answer.
    @concurrent
    static func isEnabled() async -> Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            logger.error("launch at login: \(error.localizedDescription)")
        }
    }

    static func registerOnFirstRun() {
        let key = "registeredLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        set(true)
    }
}
