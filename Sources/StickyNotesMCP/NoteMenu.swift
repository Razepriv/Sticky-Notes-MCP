import AppKit

/// The right-click menu. It is built each time it opens, so its check marks are always right.
@MainActor
final class NoteMenu: NSObject {
    private let settings: Settings
    private let onPlace: () -> Void
    private let onConnect: () -> Void
    private let onSettings: () -> Void
    private let onProblem: (String) -> Void
    /// The menu made last, which is the one on screen if one is open.
    private weak var lastMenu: NSMenu?

    init(settings: Settings, onPlace: @escaping () -> Void, onConnect: @escaping () -> Void,
         onSettings: @escaping () -> Void, onProblem: @escaping (String) -> Void) {
        self.settings = settings
        self.onPlace = onPlace
        self.onConnect = onConnect
        self.onSettings = onSettings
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
        let login = add("Open at login", #selector(toggleLogin), to: menu, isOn: LoginItem.isOn)
        // Waiting for the user to allow it in System Settings is shown as a mixed state.
        if LoginItem.needsApproval { login.state = .mixed }
        menu.addItem(.separator())
        add("Settings…", #selector(openSettings), to: menu)
        menu.addItem(withTitle: "Quit Sticky Notes MCP", action: #selector(NSApplication.terminate), keyEquivalent: "")
        lastMenu = menu
        return menu
    }

    /// Closes the menu if it is open, without animation, so that quitting is not kept waiting for it.
    func closeOpenMenu() {
        lastMenu?.cancelTrackingWithoutAnimation()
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

    @objc private func openSettings() { onSettings() }

    @objc private func toggleLogin() {
        do {
            try LoginItem.set(!LoginItem.isOn)
        } catch {
            onProblem("Open at login couldn't be changed: \(error.localizedDescription)")
        }
    }
}
