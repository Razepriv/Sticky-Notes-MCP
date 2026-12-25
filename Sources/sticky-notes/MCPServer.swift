import Foundation
import TodoCore

/// A minimal MCP server: one JSON message per line in, at most one per line out.
/// The note is opened for each call, so a replaced database file is picked up.
struct MCPServer {
    let folder: URL
    let agent: Agent
    let log: Log

    /// At most 512 characters, because agents may cut the rest. More about titles is in the tool's own description.
    static let instructions = """
        The user's sticky note. Call add_item when you finish work the user should check (kind "review"), are blocked \
        on an answer ("question"), or find a follow-up for the user ("todo"), not for routine steps. The title is read \
        later, among other projects: say what it is about, like "Check the sign-up form on staging", never "Done". \
        Pass your working folder, and "for" if known. Questions and reviews clear when the user replies, and to-dos \
        stay until the user closes them.
        """

    func respond(to line: String) -> String? {
        guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return encode(["id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let id = message["id"], let method = message["method"] as? String else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            return encode(["id": id, "result": [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "sticky-notes", "version": "1.0.0"],
                "instructions": Self.instructions,
            ] as [String: Any]])
        case "ping":
            return encode(["id": id, "result": [String: Any]()])
        case "tools/list":
            return encode(["id": id, "result": ["tools": Self.tools]])
        case "tools/call":
            let (text, isError) = call(params["name"] as? String, params["arguments"] as? [String: Any] ?? [:])
            return encode(["id": id, "result": [
                "content": [["type": "text", "text": text]], "isError": isError,
            ] as [String: Any]])
        default:
            return encode(["id": id, "error": ["code": -32601, "message": "Unknown method \(method)"]])
        }
    }

    private func call(_ tool: String?, _ arguments: [String: Any]) -> (text: String, isError: Bool) {
        func text(_ key: String) -> String? {
            (arguments[key] as? String).flatMap { $0.isVisible ? $0 : nil }
        }
        guard let folder = text("folder") else { return ("folder is required: pass your working folder.", true) }
        switch tool {
        case "add_item":
            guard let kind = text("kind").flatMap(Kind.init), kind != .permission else {
                return ("kind must be question, review, or todo.", true)
            }
            guard let title = text("title") else { return ("title is required.", true) }
            if Title.isEmptyTalk(title) {
                return ("title must say what this is about, for example \"Check the new sign-up form on staging\".", true)
            }
            if kind == .question, text("question") == nil {
                return ("question is required when kind is question.", true)
            }
            let draft = Draft(kind: kind, title: title, question: text("question"), details: text("details"),
                              prompt: text("prompt"), link: text("link"), whom: text("for"))
            let droppedLink = text("link") != nil && draft.link == nil
            return withStore("add_item") { store in
                let receipt = HookHandler.receipt(for: try store.add(
                    draft, agent: agent, folder: folder, project: Project.name(of: folder) ?? ""))
                return droppedLink
                    ? receipt + " The link was left out: only absolute file paths and https addresses work."
                    : receipt
            }
        case "list_items":
            return withStore("list_items") { store in
                let items = try store.items(folder: folder, state: text("state").flatMap(ItemState.init))
                let rows = items.map {
                    ["id": $0.id, "kind": $0.kind.rawValue, "title": $0.title, "state": $0.state.rawValue]
                }
                let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
                return String(decoding: data, as: UTF8.self)
            }
        default:
            return ("Unknown tool.", true)
        }
    }

    /// `tool` is logged, so it must be one of our own names and never the agent's text.
    private func withStore(_ tool: StaticString, _ body: (Store) throws -> String) -> (text: String, isError: Bool) {
        var failure = "The note could not be opened"
        do {
            let store = try Store(folder: self.folder)
            failure = "The note could not be updated"
            return (try body(store), false)
        } catch {
            log.write("mcp \(agent.rawValue) \(tool): \(error)")
            return ("\(failure): \(error)", true)
        }
    }

    private func encode(_ fields: [String: Any]) -> String? {
        let message = fields.merging(["jsonrpc": "2.0"]) { current, _ in current }
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: message, options: options))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func string(_ description: String, _ values: [String]? = nil) -> [String: Any] {
        var schema: [String: Any] = ["type": "string", "description": description]
        schema["enum"] = values
        return schema
    }

    private static var tools: [[String: Any]] {
        [
            [
                "name": "add_item",
                "description": "Add an item to the user's sticky note, or replace this chat's current one.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "kind": string("review: finished work to check. question: you need an answer. todo: a task for the user.",
                                       ["question", "review", "todo"]),
                        "title": string("What it is about and what happened or is needed, such as \"Check the new sign-up form on staging\". Plain words, up to 80 characters."),
                        "folder": string("Absolute path of your working folder."),
                        "for": string("Who or what this is for, such as a client, a person, or a product. Up to 60 characters. Leave it out if you don't know."),
                        "question": string("The exact question to answer. Required for kind question."),
                        "details": string("Anything the user needs to know before deciding."),
                        "prompt": string("For a todo: a complete prompt an agent could run to do it."),
                        "link": string("A file path or https address with the result."),
                    ],
                    "required": ["kind", "title", "folder"],
                ] as [String: Any],
                "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false],
            ],
            [
                "name": "list_items",
                "description": "List this folder's items and their state. State approved means the user approved it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "folder": string("Absolute path of your working folder."),
                        "state": string("Only items in this state.", ["open", "continuing", "approved", "cleared"]),
                    ],
                    "required": ["folder"],
                ] as [String: Any],
                "annotations": ["readOnlyHint": true, "openWorldHint": false],
            ],
        ]
    }
}
