import AppKit
import TodoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let folder: URL
    private let model: NoteModel
    private let connectWindow: ConnectWindow
    private let isTrial: Bool
    private let api: APIControl
    private var window: NoteWindow!
    private lazy var settingsWindow = SettingsWindow(settings: model.settings, api: api, onPlace: { [weak self] in self?.window.applyPlace() })
    private var menu: NoteMenu!
    private var timer: Timer?
    private var terminationSignal: (any DispatchSourceSignal)?

    override init() {
        // STICKY_NOTES_HOME gives a trial its own note and settings, as it does for the helper.
        let home = ProcessInfo.processInfo.environment["STICKY_NOTES_HOME"].map { URL(filePath: $0) }
        isTrial = home != nil
        let settings = Settings(defaults: home == nil ? .standard : UserDefaults(suiteName: "io.github.razepriv.sticky-notes.trial") ?? .standard)
        folder = home ?? .libraryDirectory.appending(path: "Application Support/StickyNotesMCP")
        model = NoteModel(folder: folder, settings: settings)
        connectWindow = ConnectWindow(settings: settings)
        api = APIControl(settings: settings, folder: folder)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything else: a second copy quits here, and the first one keeps its note and its agents.
        if !NoteLock.take(in: folder) { exit(0) }
        NSApp.mainMenu = mainMenu()
        menu = NoteMenu(settings: model.settings, onPlace: { [weak self] in self?.window.applyPlace() },
                        onConnect: { [connectWindow] in Task { await connectWindow.show() } },
                        onSettings: { [weak self] in self?.openSettings() },
                        onProblem: { [model] in model.report($0) })
        window = NoteWindow(model: model, openSettings: { [weak self] in self?.openSettings() }) { [menu] in menu!.make() }
        window.isInUse = { [weak self] in self?.settingsWindow.isOpen == true }
        model.start()
        window.applyPlace()
        // Otherwise a note on the desktop could start out of sight, behind the windows.
        if model.settings.place == .onDesktop { window.show() }
        api.apply()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.model.refresh()
                self?.window.updateCount()
            }
        }
        timer.tolerance = 0.2
        // Common modes, so the note keeps up while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // `kill` quits properly too, so that a running agent is stopped. The empty handler replaces the default
        // one, and unlike SIG_IGN it is not passed on to the agents.
        signal(SIGTERM) { _ in }
        terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // Not called directly: quitting waits for work on the main queue, which this handler would be blocking. The
        // common modes run it while a menu is open too, where the default mode would wait for the menu to close.
        terminationSignal?.setEventHandler {
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        }
        terminationSignal?.resume()

        let settings = model.settings
        if LoginItem.isFirstStart(app: Bundle.main.bundleURL, isTrial: isTrial, hasBeenSet: settings.hasSetLogin) {
            // Tried once. If macOS refuses, the choice is still there in the menu and in the settings.
            settings.hasSetLogin = true
            try? LoginItem.set(true)
        }
        if LoginItem.isFirstStart(app: Bundle.main.bundleURL, isTrial: isTrial, hasBeenSet: settings.hasOfferedConnect) {
            Task { [connectWindow] in await connectWindow.offer() }
        } else if settings.searchPath.isEmpty {
            Task { if let path = try? await LoginShell.searchPath() { settings.searchPath = path } }
        }
    }

    /// Not shown, because the app has no menu bar, but the keyboard shortcuts for Copy, Select All and Close work
    /// through it.
    private func mainMenu() -> NSMenu {
        let bar = NSMenu()
        let item = NSMenuItem()
        bar.addItem(item)
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        item.submenu = menu
        return bar
    }

    /// The note comes along, because it shows every change at once.
    private func openSettings() {
        window.show()
        settingsWindow.show()
    }

    /// The user opened the app again while it is running.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Waits until approvals are saved and running agents have stopped.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        menu.closeOpenMenu()
        timer?.invalidate()
        Task {
            await model.quit()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
