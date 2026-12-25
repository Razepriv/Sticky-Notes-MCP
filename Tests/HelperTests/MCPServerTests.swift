import Foundation
import Testing
@testable import TodoCore
@testable import sticky_notes

final class MCPServerTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")
    let store: Store
    let server: MCPServer

    init() throws {
        store = try Store(folder: folder)
        server = MCPServer(folder: folder, agent: .codex, log: Log(file: folder.appending(path: "helper.log")))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var log: String { (try? String(contentsOf: folder.appending(path: "helper.log"), encoding: .utf8)) ?? "" }

    func send(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        let message: [String: Any] = ["jsonrpc": "2.0", "id": 7, "method": method, "params": params]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
        let reply = try #require(server.respond(to: line))
        #expect(!reply.contains("\n"))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        #expect(object["id"] as? Int == 7)
        return object
    }

    func call(_ tool: String, _ arguments: [String: Any]) throws -> (text: String, isError: Bool) {
        let result = try #require(try send("tools/call", ["name": tool, "arguments": arguments])["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (try #require(content.first?["text"] as? String), try #require(result["isError"] as? Bool))
    }

    @Test func introducesItself() throws {
        let result = try #require(try send("initialize", ["protocolVersion": "2025-11-25"])["result"] as? [String: Any])
        #expect(result["protocolVersion"] as? String == "2025-11-25")
        #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "sticky-notes")
        #expect(MCPServer.instructions.count <= 512)
    }

    @Test func listsItsTwoTools() throws {
        let result = try #require(try send("tools/list")["result"] as? [String: Any])
        let tools = try #require(result["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ["add_item", "list_items"])
    }

    @Test func addsAndListsAnItem() throws {
        let added = try call("add_item", ["kind": "question", "title": "Send proposal", "folder": "/work",
                                          "question": "Send it to Acme?", "for": "Acme"])
        #expect(!added.isError)
        let item = try #require(try store.visibleItems().first)
        #expect(added.text == HookHandler.receipt(for: item.id))
        #expect(item.question == "Send it to Acme?")
        #expect(item.whom == "Acme")

        try store.move(item.id, from: .open, to: .approved)
        #expect(try call("list_items", ["folder": "/work", "state": "approved"]).text.contains("Send proposal"))
        #expect(try call("list_items", ["folder": "/other"]).text == "[]")
    }

    @Test func explainsWhatIsMissing() throws {
        #expect(try call("add_item", ["kind": "review", "title": "x"]).isError)
        #expect(try call("add_item", ["kind": "review", "title": "  ", "folder": "/work"]).isError)
        #expect(try call("add_item", ["kind": "permission", "title": "x", "folder": "/work"]).isError)
        #expect(try call("add_item", ["kind": "question", "title": "x", "folder": "/work"]).isError)
        #expect(try call("delete_everything", ["folder": "/work"]).isError)
        #expect(try store.visibleItems().isEmpty)
    }

    @Test func handlesOtherMessages() throws {
        #expect(server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server.respond(to: "not json")?.contains("-32700") == true)
        #expect((try send("resources/list")["error"] as? [String: Any])?["code"] as? Int == -32601)
        #expect(try send("ping")["result"] != nil)
    }

    @Test(arguments: ["\u{200B}", " \u{202E}\u{0} ", "\u{FEFF}\n"])
    func aTitleWithNothingVisibleIsMissing(title: String) throws {
        let reply = try call("add_item", ["kind": "review", "title": title, "folder": "/work"])
        #expect(reply.isError)
        #expect(reply.text == "title is required.")
        #expect(try store.visibleItems().isEmpty)
    }

    @Test func saysWhenALinkIsLeftOut() throws {
        let reply = try call("add_item", ["kind": "review", "title": "x", "folder": "/work", "link": "http://a.test"])
        let item = try #require(try store.visibleItems().first)
        #expect(!reply.isError)
        #expect(item.link == nil)
        #expect(reply.text == HookHandler.receipt(for: item.id)
            + " The link was left out: only absolute file paths and https addresses work.")

        let kept = try call("add_item", ["kind": "todo", "title": "y", "folder": "/work", "link": "/tmp/a"])
        #expect(!kept.text.contains("left out"))
    }

    @Test(arguments: ["Done!", "review", "✅ All set."])
    func asksAgainForATitleThatSaysNothing(title: String) throws {
        let result = try call("add_item", ["kind": "review", "title": title, "folder": "/work/site"])
        #expect(result.isError)
    }

    @Test func saysHowItemsClear() {
        #expect(MCPServer.instructions.contains(
            "Questions and reviews clear when the user replies, and to-dos stay until the user closes them."))
    }

    @Test func logsDatabaseFailuresWithTheToolButNotTheAgentsMistakes() throws {
        _ = try call("add_item", ["kind": "review", "folder": "/work"])
        _ = try call("delete_everything", ["folder": "/work"])
        #expect(log.isEmpty)

        try store.db.run("CREATE TRIGGER fail BEFORE INSERT ON items BEGIN SELECT RAISE(ABORT, 'no'); END")
        let reply = try call("add_item", ["kind": "review", "title": "SECRET", "folder": "/work"])
        #expect(reply.isError)
        #expect(reply.text.hasPrefix("The note could not be updated"))
        #expect(log.contains("mcp codex add_item: "))
        #expect(!log.contains("SECRET"))
    }
}
