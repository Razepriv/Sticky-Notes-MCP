import AppKit
import ServiceManagement

/// The right-click menu. It is built each time it opens, so its check marks are always right.
@MainActor
final class NoteMenu: NSObject {
    private let settings: Settings
    private let onPlace: () -> Void
    private let onConnect: () -> Void
    private let onProblem: (String) -> Void

    init(settings: Settings, onPlace: @escaping () -> Void, onConnect: @escaping () -> Void,
         onProblem: @escaping (String) -> Void) {
        self.settings = settings
        self.onPlace = onPlace
        self.onConnect = onConnect
        self.onProblem = onProblem
    }

    func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Where it lives"))
        for place in Place.allCases {
            let item = add(place.title, #selector(choosePlace), to: menu, isOn: settings.place == place)
            item.representedObject = place.rawValue
        }
        menu.addItem(.separator())
        add("Continue after approve", #selector(toggleContinue), to: menu, isOn: settings.continuesAfterApprove)
        add("Connect agents…", #selector(connect), to: menu)
        add("Open at login", #selector(toggleLogin), to: menu, isOn: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Todo Note", action: #selector(NSApplication.terminate), keyEquivalent: "")
        return menu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu, isOn: Bool = false) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    @objc private func choosePlace(_ item: NSMenuItem) {
        guard let place = (item.representedObject as? String).flatMap(Place.init) else { return }
        settings.place = place
        onPlace()
    }

    @objc private func toggleContinue() { settings.continuesAfterApprove.toggle() }

    @objc private func connect() { onConnect() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                // macOS can ask the user to allow it first.
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            onProblem("Open at login couldn't be changed: \(error.localizedDescription)")
        }
    }
}
