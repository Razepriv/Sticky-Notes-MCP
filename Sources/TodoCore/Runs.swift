import Foundation

/// Continuing an agent in the background. The question is `continuing` while its agent works.
extension Store {
    /// The agent finished: its question is approved and its reply is there to review,
    /// unless the chat got a question or review after this one during the run, even one closed since.
    public func finishRun(_ itemID: String, reply: String) throws {
        try transaction {
            guard let chat = try continuingItem(itemID)?.chat,
                  try move(itemID, from: .continuing, to: .approved),
                  try !hasStatusItem(chat: chat, after: itemID) else { return }
            try add(.review(of: reply), chat: chat)
        }
    }

    /// Whether the chat got a question or review after this item was added, whatever its state now.
    /// Adding one closes the open one before it, so the rowid order is the order the chat saw them in.
    private func hasStatusItem(chat: Chat, after itemID: String) throws -> Bool {
        try !db.run("""
            SELECT 1 FROM items WHERE agent = ? AND chat_id = ? AND kind IN ('question', 'review')
              AND rowid > (SELECT rowid FROM items WHERE id = ?)
            LIMIT 1
            """, [.text(chat.agent.rawValue), .text(chat.id), .text(itemID)]).isEmpty
    }

    /// The agent did not finish: its question comes back, unless the chat has a newer item by now.
    public func failRun(_ itemID: String, marker: String) throws {
        try transaction {
            guard let item = try continuingItem(itemID) else { return }
            let isReplaced = try item.chat.map { try hasItem(chat: $0, kinds: [.question, .review], state: .open) }
            if isReplaced == true {
                try move(itemID, from: .continuing, to: .cleared)
            } else {
                try move(itemID, from: .continuing, to: .open, marker: marker)
            }
        }
    }

    /// For when the app starts: nothing is running yet, so anything still `continuing` was cut off.
    public func failAllRuns(marker: String) throws {
        try transaction {
            for item in try select("WHERE items.state = 'continuing'") { try failRun(item.id, marker: marker) }
        }
    }

    /// Starts a run for an open item that has a chat, and says whether it did.
    /// It changes nothing if the chat already has a running question: two runs would write to the same chat at once.
    public func startRun(_ itemID: String) throws -> Bool {
        try transaction {
            guard let chat = try select("WHERE items.id = ? AND items.state = 'open'", [.text(itemID)]).first?.chat,
                  try !isRunning(chat: chat) else { return false }
            return try move(itemID, from: .open, to: .continuing)
        }
    }

    private func isRunning(chat: Chat) throws -> Bool {
        try !select("WHERE items.agent = ? AND items.chat_id = ? AND items.state = 'continuing' AND items.kind = 'question'",
                    [.text(chat.agent.rawValue), .text(chat.id)]).isEmpty
    }

    private func continuingItem(_ itemID: String) throws -> Item? {
        try select("WHERE items.id = ? AND items.state = 'continuing'", [.text(itemID)]).first
    }
}
