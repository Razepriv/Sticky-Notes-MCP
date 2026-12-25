import Foundation
import ServiceManagement

/// Whether macOS starts the app when the user logs in.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// It is set, but the user has to allow it in System Settings first.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// The first time the app runs from the Applications folder it turns this on by itself, and never again: once the
    /// user has turned it off, it stays off. A trial, or a copy in a build folder, never does. The offer to connect the
    /// agents follows the same rule.
    static func isFirstStart(app: URL, isTrial: Bool, hasBeenSet: Bool) -> Bool {
        let folder = app.deletingLastPathComponent().path
        return !isTrial && !hasBeenSet && [URL.applicationDirectory.path, NSHomeDirectory() + "/Applications", "/Applications"].contains(folder)
    }

    /// The approval can only be given in System Settings, so that opens where it is needed.
    static func set(_ isOn: Bool) throws {
        if isOn, !needsApproval { try SMAppService.mainApp.register() }
        if !isOn { try SMAppService.mainApp.unregister() }
        if isOn, needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
