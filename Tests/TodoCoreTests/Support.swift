import Foundation
@testable import TodoCore

let chatA = Chat(agent: .claude, id: "11111111-1111-4111-8111-111111111111", folder: "/work/site")!
let chatB = Chat(agent: .claude, id: "22222222-2222-4222-8222-222222222222", folder: "/work/site")!

/// A store in a temporary folder with a clock the test controls.
final class Note {
    let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var store: Store!

    init() throws { store = try Store(folder: folder, now: { [unowned self] in time }) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func wait(_ seconds: TimeInterval) { time += seconds }
    func titles() throws -> [String] { try store.visibleItems().map(\.title) }

    func addFromTool(_ kind: Kind, _ title: String, to chat: Chat) throws {
        let id = try store.add(Draft(kind: kind, title: title, question: "OK?"), agent: chat.agent, folder: chat.folder)
        try store.attach(itemID: id, to: chat)
    }
}
