import Foundation
import TodoCore
@testable import StickyNotesMCP

let claudeChat = Chat(agent: .claude, id: "11111111-1111-4111-8111-111111111111", folder: "/private/tmp")!
let codexChat = Chat(agent: .codex, id: "22222222-2222-4222-8222-222222222222", folder: "/private/tmp")!

@MainActor
final class FakeDesktop: Desktop {
    var installed: Set<String> = [Agent.claude.appID, Agent.codex.appID]
    var events: [String] = []

    func isInstalled(_ appID: String) -> Bool { installed.contains(appID) }
    func openApp(_ appID: String) { events.append("app \(appID)") }
    func open(_ url: URL, with appID: String?) { events.append("open \(url.absoluteString) with \(appID ?? "default")") }
    func reveal(_ file: URL) { events.append("reveal \(file.path)") }
}

/// A note app in a temporary folder, with a clock the test controls and stand-ins for the agents' commands.
@MainActor
final class App {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")
    let desktop = FakeDesktop()
    let settings: Settings
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var model: NoteModel!
    private(set) var store: Store!
    private let defaultsName = "sticky-notes-tests-\(UUID().uuidString)"

    init() throws {
        settings = Settings(defaults: UserDefaults(suiteName: defaultsName)!)
        store = try Store(folder: folder, now: { [unowned self] in time })
        model = newModel()
        model.start()
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    func newModel() -> NoteModel {
        NoteModel(folder: folder, settings: settings, desktop: desktop, now: { [unowned self] in time })
    }

    func add(_ kind: Kind, _ title: String, question: String? = nil, link: String? = nil, chat: Chat? = claudeChat) throws -> Item {
        let id = try store.add(Draft(kind: kind, title: title, question: question, link: link),
                               agent: chat?.agent ?? .claude, folder: "/private/tmp")
        if let chat { try store.attach(itemID: id, to: chat) }
        model.refresh()
        return model.items.first { $0.id == id }!
    }

    func hook(_ name: String, _ fields: [String: Any] = [:], chat: Chat = claudeChat) throws {
        let event = fields.merging(["hook_event_name": name, "session_id": chat.id, "cwd": chat.folder]) { $1 }
        try HookHandler(store: store, agent: chat.agent).handle(JSONSerialization.data(withJSONObject: event))
    }

    func wait(_ seconds: TimeInterval) {
        time += seconds
        model.refresh()
    }

    func state(_ item: Item) throws -> ItemState? {
        try store.items(folder: item.folder).first { $0.id == item.id }?.state
    }

    /// Puts a script named `claude` or `codex` in the search path. `$ARGS` is a file for its arguments.
    func standIn(for agent: Agent, _ script: String) throws {
        let bin = folder.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let text = "#!/bin/sh\nARGS='\(folder.path)/args'\n\(script)\n"
        _ = FileManager.default.createFile(atPath: bin.appending(path: agent.rawValue).path, contents: Data(text.utf8),
                                           attributes: [.posixPermissions: 0o755])
        settings.searchPath = "\(bin.path):/usr/bin:/bin"
    }

    func text(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }

    /// Waits for real programs, so it uses the real clock.
    func until(_ condition: () throws -> Bool) async rethrows -> Bool {
        for _ in 0..<500 {
            if try condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}
