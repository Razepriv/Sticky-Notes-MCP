import Foundation

/// Tracks when each chat's current turn started. A chat is active while it has a turn in progress.
extension Store {
    public func startTurn(chat: Chat, name: String?) throws {
        try db.run("""
            INSERT INTO chats (agent, chat_id, chat_name, folder, turn_started_at, last_event_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (agent, chat_id) DO UPDATE SET chat_name = coalesce(excluded.chat_name, chat_name),
              folder = excluded.folder, turn_started_at = excluded.turn_started_at,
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
            ON CONFLICT (agent, chat_id) DO UPDATE SET chat_name = excluded.chat_name
            """, [.text(chat.agent.rawValue), .text(chat.id), .text(name), .text(chat.folder), .real(timestamp)])
    }
}
