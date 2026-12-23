import Foundation
import TodoCore

/// A minimal MCP server: one JSON message per line in, at most one per line out.
struct MCPServer {
    let store: Store
    let agent: Agent

    static let instructions = """
        Todo Note is the user's sticky note. Call add_item when you finish work the user should check \
        (kind "review"), when you are blocked on an answer from the user (kind "question"), or when you find a \
        follow-up task for the user (kind "todo"). Do not add items for quick replies or routine steps. Use a \
        short, specific title. Always pass your working folder. Items clear themselves when the user replies.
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
                "serverInfo": ["name": "todo-note", "version": "1.0.0"],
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
            (arguments[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        guard let folder = text("folder") else { return ("folder is required: pass your working folder.", true) }
        do {
            switch tool {
            case "add_item":
                guard let kind = text("kind").flatMap(Kind.init), kind != .permission else {
                    return ("kind must be question, review, or todo.", true)
                }
                guard let title = text("title") else { return ("title is required.", true) }
                if kind == .question, text("question") == nil {
                    return ("question is required when kind is question.", true)
                }
                let draft = Draft(kind: kind, title: title, question: text("question"), details: text("details"),
                                  prompt: text("prompt"), link: text("link"))
                return (HookHandler.receipt(for: try store.add(draft, agent: agent, folder: folder)), false)
            case "list_items":
                let items = try store.items(folder: folder, state: text("state").flatMap(ItemState.init))
                let rows = items.map {
                    ["id": $0.id, "kind": $0.kind.rawValue, "title": $0.title, "state": $0.state.rawValue]
                }
                let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
                return (String(decoding: data, as: UTF8.self), false)
            default:
                return ("Unknown tool.", true)
            }
        } catch {
            return ("The note could not be updated: \(error)", true)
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
                        "title": string("Short and specific, up to 80 characters."),
                        "folder": string("Absolute path of your working folder."),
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
