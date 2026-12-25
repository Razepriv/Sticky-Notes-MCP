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

    private static let eventNames: Set<String> = [
        "UserPromptSubmit", "PermissionRequest", "Notification", "PostToolUse", "PostToolUseFailure", "Stop",
        "Interrupt",
    ]

    /// For the log. The name comes from outside, so only known names are ever repeated.
    public static func eventName(in input: Data) -> String {
        let event = try? JSONSerialization.jsonObject(with: input) as? [String: Any]
        guard let name = event?["hook_event_name"] as? String, eventNames.contains(name) else { return "unknown event" }
        return name
    }

    public func handle(_ input: Data) throws {
        guard let event = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let name = event["hook_event_name"] as? String, let session = event["session_id"] as? String,
              let chat = Chat(agent: agent, id: session, folder: event["cwd"] as? String ?? "") else {
            throw HookError(description: "event is missing its name or a valid session ID")
        }
        let wantsName = try store.transaction { try apply(name, event, to: chat) }
        // Saved first and outside the transaction: searching a transcript can take longer than a hook has.
        guard wantsName else { return }
        var chatName = savedName(event)
        if name == "UserPromptSubmit" {
            chatName = chatName ?? ChatName.fallback(folder: chat.folder, prompt: event["prompt"] as? String ?? "")
        }
        if let chatName { try store.rename(chat: chat, to: chatName) }
    }

    /// Makes the event's changes, and says whether the chat's name should be looked up.
    private func apply(_ name: String, _ event: [String: Any], to chat: Chat) throws -> Bool {
        // The app started this run and records the result itself.
        if try store.hasItem(chat: chat, kinds: [.question], state: .continuing) {
            if name == "PostToolUse" { _ = try attachItem(event, to: chat) }
            // A reply typed in the chat takes back an approval that still waits there. The running question is
            // not open, so the clear leaves it alone. The app's own messages arrive with nothing else open.
            if name == "UserPromptSubmit", !isAutomatic(event["prompt"] as? String ?? "") {
                try store.clear([.question, .review], chat: chat)
            }
            return false
        }
        let tool = event["tool_name"] as? String ?? "a tool"
        let subagent = (event["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }

        switch name {
        case "UserPromptSubmit":
            let automatic = isAutomatic(event["prompt"] as? String ?? "")
            try store.startTurn(chat: chat, name: nil, restarting: !automatic)
            if automatic { return false }
            try store.clear([.question, .review], chat: chat)
            try store.clearPermissions(.mainAgent, chat: chat)

        case "PermissionRequest":
            if isOwnTool(tool) { return false }
            try store.addPermission(request(for: tool, event), tool: tool, subagent: subagent, chat: chat)

        case "Notification":
            guard agent == .claude, event["notification_type"] as? String == "permission_prompt" else { return false }
            try store.revealPermissions(chat: chat, message: event["message"] as? String ?? "")
            return false

        case "PostToolUse", "PostToolUseFailure":
            try store.clearPermissions(.tool(tool, subagent: subagent), chat: chat)
            return try name == "PostToolUse" && attachItem(event, to: chat)

        case "Stop":
            if isPaused(event) {
                try store.clearPermissions(.mainAgent, chat: chat)
            } else {
                try finishTurn(event, chat: chat)
            }

        case "Interrupt":
            try store.clearPermissions(.all, chat: chat)
            _ = try store.endTurn(chat: chat)
            return false

        default:
            return false
        }
        return true
    }

    private func finishTurn(_ event: [String: Any], chat: Chat) throws {
        try store.clearPermissions(.all, chat: chat)
        guard let length = try store.endTurn(chat: chat), length >= Store.longTurn,
              try !store.hasItem(chat: chat, kinds: [.question, .review], state: .open),
              // One the user has approved already must not come back as a second review.
              try !store.hasStatusItem(chat: chat, since: store.timestamp - length) else { return }
        try store.add(.review(of: event["last_assistant_message"] as? String ?? ""), chat: chat)
    }

    private func request(for tool: String, _ event: [String: Any]) -> Draft {
        switch (agent, tool) {
        case (.claude, "AskUserQuestion"):
            let input = event["tool_input"] as? [String: Any]
            let first = (input?["questions"] as? [[String: Any]])?.first?["question"] as? String
            let question = first.flatMap { $0.isVisible ? $0 : nil }
            return Draft(kind: .permission, title: question ?? "Answer a question", question: question)
        case (.claude, "ExitPlanMode"):
            let plan = (event["tool_input"] as? [String: Any])?["plan"] as? String
            let subject = plan.flatMap(Title.summary)
            return Draft(kind: .permission, title: subject.map { "Review the plan: \($0)" } ?? "Review the plan", details: plan)
        default:
            return Title.request(for: tool, event["tool_input"] as? [String: Any] ?? [:])
        }
    }

    /// Claude also submits prompts of its own, and only their beginnings tell them apart.
    private func isAutomatic(_ prompt: String) -> Bool {
        let text = prompt.drop(while: \.isWhitespace)
        let beginnings = ["<task-notification", "<agent-message", "<cross-session-message",
                          "Another Claude session sent a message:"]
        return agent == .claude && beginnings.contains { text.hasPrefix($0) }
    }

    /// Claude stops while a subagent or workflow is still working, and carries on when it reports back.
    private func isPaused(_ event: [String: Any]) -> Bool {
        let tasks = event["background_tasks"] as? [[String: Any]] ?? []
        return agent == .claude && tasks.contains {
            ["subagent", "workflow"].contains($0["type"] as? String) && $0["status"] as? String == "running"
        }
    }

    private func attachItem(_ event: [String: Any], to chat: Chat) throws -> Bool {
        let addTools = ["mcp__sticky-notes__add_item", "mcp__sticky_notes__add_item"]
        guard let tool = event["tool_name"] as? String, addTools.contains(tool),
              let id = Self.itemID(in: event["tool_response"]) else { return false }
        try store.attach(itemID: id, to: chat)
        return true
    }

    /// The text `add_item` returns. Agents wrap tool results differently, so the ID is found by its marker.
    public static func receipt(for itemID: String) -> String { "Added to the note. [sticky-notes-item:\(itemID)]" }

    static func itemID(in response: Any?) -> String? {
        guard let response,
              let data = try? JSONSerialization.data(withJSONObject: response, options: .fragmentsAllowed),
              let match = String(decoding: data, as: UTF8.self).firstMatch(of: /\[sticky-notes-item:([0-9a-f-]{36})\]/)
        else { return nil }
        return String(match.1)
    }

    private func isOwnTool(_ name: String) -> Bool {
        name.replacing("-", with: "_").hasPrefix("mcp__sticky_notes__")
    }

    private func savedName(_ event: [String: Any]) -> String? {
        guard agent == .claude else { return nil }
        if let title = (event["session_title"] as? String).flatMap(ChatName.clean) { return title }
        return (event["transcript_path"] as? String).flatMap(ChatName.fromClaudeTranscript)
    }
}
