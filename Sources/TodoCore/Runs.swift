import Foundation

/// Continuing an agent in the background. The question is `continuing` while its agent works.
extension Store {
    /// The agent finished: its question is approved and its reply is there to review,
    /// unless the agent added an item of its own during the run.
    public func finishRun(_ itemID: String, reply: String) throws {
        try transaction {
            guard let chat = try continuingItem(itemID)?.chat,
                  try move(itemID, from: .continuing, to: .approved),
                  try !hasItem(chat: chat, kinds: [.question, .review], state: .open) else { return }
            try add(.review(of: reply), chat: chat)
        }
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

    private func continuingItem(_ itemID: String) throws -> Item? {
        try select("WHERE items.id = ? AND items.state = 'continuing'", [.text(itemID)]).first
    }
}
