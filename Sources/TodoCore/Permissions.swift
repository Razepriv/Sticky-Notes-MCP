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
            // A second request must not restart the first one's wait, or hide it.
            let waiting = try db.run("""
                SELECT created_at, visible_at FROM items WHERE agent = ? AND chat_id = ? AND kind = 'permission'
                  AND state = 'open' AND tool_name = ? AND subagent_id IS ?
                """, [.text(chat.agent.rawValue), .text(chat.id), .text(tool.cleanedName),
                      Value(subagent?.cleanedName)]).first
            try clearPermissions(.tool(tool, subagent: subagent), chat: chat)
            _ = try insert(draft, agent: chat.agent, chatID: chat.id, folder: chat.folder, project: project(of: chat), source: .hook,
                           tool: tool.cleanedName, subagent: subagent?.cleanedName,
                           createdAt: waiting?["created_at"]?.double,
                           visibleAt: waiting.map { $0["visible_at"]?.double } ?? visibleAt)
        }
    }

    /// Shows the requests that have waited long enough. If `message` ends with the tool of some of them,
    /// only those: the others may have been answered already. Its wording is not documented.
    public func revealPermissions(chat: Chat, message: String = "") throws {
        let waiting = """
            agent = ? AND chat_id = ? AND kind = 'permission' AND state = 'open' AND visible_at IS NULL
              AND created_at <= ?
            """
        let values: [Value] = [.text(chat.agent.rawValue), .text(chat.id),
                               .real(timestamp - Self.notificationDelay)]
        try transaction {
            let named = try db.run("SELECT DISTINCT tool_name FROM items WHERE \(waiting)", values)
                .compactMap { $0["tool_name"]?.string }
                .filter { message.hasSuffix(" \($0)") }
            let only = named.isEmpty ? "" : " AND tool_name IN (\(named.map { _ in "?" }.joined(separator: ", ")))"
            try db.run("UPDATE items SET visible_at = ?, updated_at = ? WHERE \(waiting)\(only)",
                       [.real(timestamp), .real(timestamp)] + values + named.map(Value.text))
        }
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
