/// Permission requests are kept per chat, tool, and subagent. A nil subagent is the main agent.
extension Store {
    public enum PermissionScope {
        /// A tool finished.
        case tool(String, subagent: String?)
        /// Subagents can still be waiting while the main agent moves on.
        case mainAgent
        case all
    }

    public func addPermission(_ draft: Draft, tool: String, subagent: String?, chat: Chat) throws {
        // Claude says when a request is still waiting; Codex does not, so its requests show after a delay.
        let visibleAt = chat.agent == .codex ? timestamp + Self.permissionDelay : nil
        try transaction {
            try clearPermissions(.tool(tool, subagent: subagent), chat: chat)
            _ = try insert(draft, agent: chat.agent, chatID: chat.id, folder: chat.folder, source: .hook,
                           tool: tool.cleanedName, subagent: subagent?.cleanedName, visibleAt: visibleAt)
        }
    }

    public func revealPermissions(chat: Chat) throws {
        try db.run("""
            UPDATE items SET visible_at = ?, updated_at = ? WHERE agent = ? AND chat_id = ? AND kind = 'permission'
              AND state = 'open' AND visible_at IS NULL AND created_at <= ?
            """, [.real(timestamp), .real(timestamp), .text(chat.agent.rawValue), .text(chat.id),
                  .real(timestamp - Self.notificationDelay)])
    }

    public func clearPermissions(_ scope: PermissionScope, chat: Chat) throws {
        switch scope {
        case .tool(let tool, let subagent):
            try clearOpen(.permission, chat: chat, and: "tool_name = ? AND subagent_id IS ?",
                          [.text(tool.cleanedName), Value(subagent?.cleanedName)])
        case .mainAgent:
            try clearOpen(.permission, chat: chat, and: "subagent_id IS NULL")
        case .all:
            try clearOpen(.permission, chat: chat)
        }
    }
}

private extension String {
    var cleanedName: String { cleanedLine(to: 200) }
}
