import Foundation
import Testing
import TodoCore
@testable import todo_note

struct MCPServerTests {
    let store: Store
    let server: MCPServer

    init() throws {
        store = try Store(folder: FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)"))
        server = MCPServer(store: store, agent: .codex)
    }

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
        #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "todo-note")
        #expect(MCPServer.instructions.count <= 512)
    }

    @Test func listsItsTwoTools() throws {
        let result = try #require(try send("tools/list")["result"] as? [String: Any])
        let tools = try #require(result["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ["add_item", "list_items"])
    }

    @Test func addsAndListsAnItem() throws {
        let added = try call("add_item", ["kind": "question", "title": "Send proposal", "folder": "/work",
                                          "question": "Send it to Acme?"])
        #expect(!added.isError)
        let item = try #require(try store.visibleItems().first)
        #expect(added.text == HookHandler.receipt(for: item.id))
        #expect(item.question == "Send it to Acme?")

        try store.setState(.approved, itemID: item.id)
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
}
