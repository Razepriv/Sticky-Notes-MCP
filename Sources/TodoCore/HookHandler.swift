import Foundation

public struct HookError: Error, CustomStringConvertible {
    public let description: String
}

/// Turns one hook event into changes on the note. Claude Code and Codex send the same field names.
public struct HookHandler {
    let store: Store
    let agent: Agent

    public init(store: Store, agent: Agent) {
        self.store = store
        self.agent = agent
    }

    public func handle(_ input: Data) throws {
        guard let event = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let name = event["hook_event_name"] as? String, let session = event["session_id"] as? String,
              let chat = Chat(agent: agent, id: session, folder: event["cwd"] as? String ?? "") else {
            throw HookError(description: "event is missing its name or a valid session ID")
        }
        // The app started this run and records the result itself.
        if try store.hasItem(chat: chat, kinds: [.question], state: .continuing) { return }

        switch name {
        case "UserPromptSubmit":
            let prompt = event["prompt"] as? String ?? ""
            try store.startTurn(chat: chat, name: savedName(event)
                ?? ChatName.fallback(folder: chat.folder, prompt: prompt))
            try store.clear([.permission, .question, .review], chat: chat)

        case "PermissionRequest":
            let tool = event["tool_name"] as? String ?? "a tool"
            if isOwnTool(tool) { return }
            try updateName(event, chat: chat)
            try store.add(Draft(kind: .permission, title: "Allow \(tool)?"), chat: chat)

        case "PostToolUse":
            try store.clear([.permission], chat: chat)
            if isOwnTool(event["tool_name"] as? String ?? ""), let id = Self.itemID(in: event["tool_response"]) {
                try updateName(event, chat: chat)
                try store.attach(itemID: id, to: chat)
            }

        case "Stop":
            try updateName(event, chat: chat)
            try store.claimUnattachedItems(chat: chat)
            try store.clear([.permission], chat: chat)
            let length = try store.endTurn(chat: chat) ?? 0
            let hasItem = try store.hasItem(chat: chat, kinds: [.question, .review], state: .open)
            if length >= Store.longTurn, !hasItem {
                let message = event["last_assistant_message"] as? String ?? ""
                let firstLine = message.split(whereSeparator: \.isNewline).first.map(String.init)
                try store.add(Draft(kind: .review, title: firstLine ?? "Finished working", details: message), chat: chat)
            }

        default: break
        }
    }

    /// The text `add_item` returns. Agents wrap tool results differently, so the ID is found by its marker.
    public static func receipt(for itemID: String) -> String { "Added to the note. [todo-note-item:\(itemID)]" }

    static func itemID(in response: Any?) -> String? {
        guard let response,
              let data = try? JSONSerialization.data(withJSONObject: response, options: .fragmentsAllowed),
              let match = String(decoding: data, as: UTF8.self).firstMatch(of: /\[todo-note-item:([0-9a-f-]{36})\]/)
        else { return nil }
        return String(match.1)
    }

    private func isOwnTool(_ name: String) -> Bool {
        name.replacing("-", with: "_").hasPrefix("mcp__todo_note__")
    }

    private func savedName(_ event: [String: Any]) -> String? {
        guard agent == .claude, let path = event["transcript_path"] as? String else { return nil }
        return ChatName.fromClaudeTranscript(at: path)
    }

    private func updateName(_ event: [String: Any], chat: Chat) throws {
        if let name = savedName(event) { try store.rename(chat: chat, to: name) }
    }
}
