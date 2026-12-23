import Foundation

/// What is remembered about each chat: its name, its folder, and when the current turn started.
extension Store {
    /// With `restarting` false, a turn already in progress keeps its start.
    public func startTurn(chat: Chat, name: String?, restarting: Bool = true) throws {
        let start = restarting ? "excluded.turn_started_at" : "coalesce(turn_started_at, excluded.turn_started_at)"
        try db.run("""
            INSERT INTO chats (agent, chat_id, chat_name, folder, turn_started_at, last_event_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (agent, chat_id) DO UPDATE SET chat_name = coalesce(excluded.chat_name, chat_name),
              folder = coalesce(nullif(excluded.folder, ''), folder), turn_started_at = \(start),
              last_event_at = excluded.last_event_at
            """, [.text(chat.agent.rawValue), .text(chat.id), Value(name), .text(chat.folder),
                  .real(timestamp), .real(timestamp)])
    }

    /// Ends the turn and returns how long it took, or nil if its start was never seen.
    public func endTurn(chat: Chat) throws -> TimeInterval? {
        let key: [Value] = [.text(chat.agent.rawValue), .text(chat.id)]
        let started = try db.run("SELECT turn_started_at FROM chats WHERE agent = ? AND chat_id = ?", key)
            .first?["turn_started_at"]?.double
        try db.run("UPDATE chats SET turn_started_at = NULL, last_event_at = ? WHERE agent = ? AND chat_id = ?",
                   [.real(timestamp)] + key)
        return started.map { timestamp - $0 }
    }

    public func rename(chat: Chat, to name: String) throws {
        try db.run("""
            INSERT INTO chats (agent, chat_id, chat_name, folder, last_event_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT (agent, chat_id) DO UPDATE SET chat_name = excluded.chat_name,
              last_event_at = excluded.last_event_at
            """, [.text(chat.agent.rawValue), .text(chat.id), .text(name), .text(chat.folder), .real(timestamp)])
    }
}
