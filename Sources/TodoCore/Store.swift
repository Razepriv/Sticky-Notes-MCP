import Foundation

public final class Store {
    public static let permissionDelay: TimeInterval = 10
    public static let longTurn: TimeInterval = 120
    public static let keepClosedItems: TimeInterval = 30 * 24 * 60 * 60

    let db: Database
    let now: () -> Date

    public init(folder: URL, now: @escaping () -> Date = Date.init) throws {
        self.now = now
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let path = folder.appending(path: "items.sqlite").path
        if !files.fileExists(atPath: path) {
            // SQLite gives its side files the same permissions as this one.
            close(open(path, O_CREAT | O_WRONLY, 0o600))
        }
        db = try Database(path: path)
        try db.retryingWhileBusy { try db.run("PRAGMA journal_mode=WAL") }
        try createTables()
    }

    private func createTables() throws {
        try db.run("""
            CREATE TABLE IF NOT EXISTS items (
              id TEXT PRIMARY KEY, kind TEXT NOT NULL, agent TEXT NOT NULL, chat_id TEXT,
              folder TEXT NOT NULL, title TEXT NOT NULL, question TEXT, details TEXT, prompt TEXT,
              link TEXT, source TEXT NOT NULL, state TEXT NOT NULL, marker TEXT,
              created_at REAL NOT NULL, updated_at REAL NOT NULL, closed_at REAL)
            """)
        try db.run("""
            CREATE TABLE IF NOT EXISTS chats (
              agent TEXT NOT NULL, chat_id TEXT NOT NULL, chat_name TEXT, folder TEXT NOT NULL,
              turn_started_at REAL, last_event_at REAL NOT NULL, PRIMARY KEY (agent, chat_id))
            """)
    }

    // MARK: Adding

    /// Saves an item from the MCP tool. Its chat is not known yet; `attach` fills that in.
    public func add(_ draft: Draft, agent: Agent, folder: String) throws -> String {
        try insert(draft, agent: agent, chatID: nil, folder: folder.folderPath, source: .tool)
    }

    /// Saves an item from a hook, replacing the chat's current one.
    public func add(_ draft: Draft, chat: Chat) throws {
        try db.transaction {
            try clearOpen(slot(of: draft.kind), chat: chat)
            _ = try insert(draft, agent: chat.agent, chatID: chat.id, folder: chat.folder, source: .hook)
        }
    }

    /// Links an item to the chat it came from and applies the one-item-per-chat rules.
    public func attach(itemID: String, to chat: Chat) throws {
        try db.transaction {
            let match = try db.run(
                "SELECT kind, title FROM items WHERE id = ? AND agent = ? AND chat_id IS NULL",
                [.text(itemID), .text(chat.agent.rawValue)]).first
            guard let match, let kind = match["kind"]?.string.flatMap(Kind.init),
                  let title = match["title"]?.string else { return }

            var createdAt: Double?
            if kind == .todo {
                createdAt = try db.run("""
                    SELECT created_at FROM items WHERE agent = ? AND chat_id = ? AND kind = 'todo'
                      AND state = 'open' AND title = ? COLLATE NOCASE
                    """, [.text(chat.agent.rawValue), .text(chat.id), .text(title)]).first?["created_at"]?.double
                try db.run("""
                    UPDATE items SET state = 'cleared', closed_at = ? WHERE agent = ? AND chat_id = ?
                      AND kind = 'todo' AND state = 'open' AND title = ? COLLATE NOCASE
                    """, [.real(timestamp), .text(chat.agent.rawValue), .text(chat.id), .text(title)])
            } else {
                try clearOpen(slot(of: kind), chat: chat)
            }
            try db.run("""
                UPDATE items SET chat_id = ?, folder = ?, created_at = coalesce(?, created_at), updated_at = ?
                WHERE id = ?
                """, [.text(chat.id), .text(chat.folder), createdAt.map(Value.real) ?? .null,
                      .real(timestamp), .text(itemID)])
        }
    }

    // MARK: Changing

    public func setState(_ state: ItemState, itemID: String, marker: String? = nil) throws {
        let isClosed = state == .approved || state == .cleared
        try db.run("UPDATE items SET state = ?, marker = ?, updated_at = ?, closed_at = ? WHERE id = ?",
                   [.text(state.rawValue), Value(marker), .real(timestamp),
                    isClosed ? .real(timestamp) : .null, .text(itemID)])
    }

    /// Clears the chat's open items of these kinds. To-dos are only ever closed by the user.
    public func clear(_ kinds: [Kind], chat: Chat) throws {
        try clearOpen(kinds.filter { $0 != .todo }, chat: chat)
    }

    public func deleteOldItems() throws {
        try db.run("DELETE FROM items WHERE closed_at < ?", [.real(timestamp - Self.keepClosedItems)])
    }

    // MARK: Reading

    /// What the note shows, in order.
    public func visibleItems() throws -> [Item] {
        let items = try select("WHERE items.state IN ('open', 'continuing')").filter {
            $0.kind != .permission || now().timeIntervalSince($0.createdAt) >= Self.permissionDelay
        }
        // A permission request covers the chat's other status item until it is answered.
        let covered = Set(items.filter { $0.kind == .permission }.map { "\($0.agent) \($0.chatID ?? "")" })
        let order: [Kind] = [.permission, .question, .review, .todo]
        return items
            .filter { [.permission, .todo].contains($0.kind) || !covered.contains("\($0.agent) \($0.chatID ?? "")") }
            .sorted { (order.firstIndex(of: $0.kind)!, $0.createdAt) < (order.firstIndex(of: $1.kind)!, $1.createdAt) }
    }

    public func items(folder: String, state: ItemState? = nil) throws -> [Item] {
        let filter = state == nil ? "" : " AND items.state = ?"
        return try select("WHERE items.folder = ?\(filter) ORDER BY items.created_at",
                          [.text(folder.folderPath)] + (state.map { [.text($0.rawValue)] } ?? []))
    }

    public func hasItem(chat: Chat, kinds: [Kind], state: ItemState) throws -> Bool {
        try select("WHERE items.agent = ? AND items.chat_id = ? AND items.state = ?",
                   [.text(chat.agent.rawValue), .text(chat.id), .text(state.rawValue)])
            .contains { kinds.contains($0.kind) }
    }

    // MARK: Helpers

    var timestamp: Double { now().timeIntervalSince1970 }

    /// Questions and reviews share one slot per chat. Permission requests have their own.
    private func slot(of kind: Kind) -> [Kind] {
        switch kind {
        case .permission: [.permission]
        case .question, .review: [.question, .review]
        case .todo: []
        }
    }

    private func clearOpen(_ kinds: [Kind], chat: Chat) throws {
        for kind in kinds {
            try db.run("""
                UPDATE items SET state = 'cleared', updated_at = ?, closed_at = ?
                WHERE agent = ? AND chat_id = ? AND kind = ? AND state = 'open'
                """, [.real(timestamp), .real(timestamp), .text(chat.agent.rawValue), .text(chat.id),
                      .text(kind.rawValue)])
        }
    }

    private func insert(_ draft: Draft, agent: Agent, chatID: String?, folder: String, source: Source) throws -> String {
        let id = UUID().uuidString.lowercased()
        try db.run("""
            INSERT INTO items (id, kind, agent, chat_id, folder, title, question, details, prompt, link,
              source, state, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'open', ?, ?)
            """, [.text(id), .text(draft.kind.rawValue), .text(agent.rawValue), Value(chatID), .text(folder),
                  .text(draft.title), Value(draft.question), Value(draft.details), Value(draft.prompt),
                  Value(draft.link), .text(source.rawValue), .real(timestamp), .real(timestamp)])
        return id
    }

    private func select(_ rest: String, _ values: [Value] = []) throws -> [Item] {
        try db.run("""
            SELECT items.*, chats.chat_name FROM items
            LEFT JOIN chats ON chats.agent = items.agent AND chats.chat_id = items.chat_id \(rest)
            """, values).compactMap(Item.init)
    }
}

extension Item {
    init?(_ row: [String: Value]) {
        guard let id = row["id"]?.string, let kind = row["kind"]?.string.flatMap(Kind.init),
              let agent = row["agent"]?.string.flatMap(Agent.init), let folder = row["folder"]?.string,
              let title = row["title"]?.string, let source = row["source"]?.string.flatMap(Source.init),
              let state = row["state"]?.string.flatMap(ItemState.init),
              let createdAt = row["created_at"]?.double else { return nil }
        self.init(id: id, kind: kind, agent: agent, chatID: row["chat_id"]?.string,
                  chatName: row["chat_name"]?.string, folder: folder, title: title,
                  question: row["question"]?.string, details: row["details"]?.string,
                  prompt: row["prompt"]?.string, link: row["link"]?.string, source: source, state: state,
                  marker: row["marker"]?.string, createdAt: Date(timeIntervalSince1970: createdAt))
    }
}
