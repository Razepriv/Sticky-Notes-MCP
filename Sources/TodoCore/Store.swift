import Foundation

public final class Store {
    public static let permissionDelay: TimeInterval = 10
    /// How long a request must have waited before Claude's notification shows it.
    public static let notificationDelay: TimeInterval = 5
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
        _ = try db.retryingWhileBusy { try db.run("PRAGMA journal_mode=WAL") }
        try createTables()
    }

    private func createTables() throws {
        // Checked first, so that opening an existing note never needs the write lock.
        guard try version() < 2 else { return }
        try transaction {
            // Another helper may have done it while this one waited for the lock.
            switch try version() {
            case 0: break
            case 1:
                try db.run("ALTER TABLE items ADD COLUMN whom TEXT")
                try db.run("PRAGMA user_version = 2")
                return
            default: return
            }
            try db.run("""
                CREATE TABLE IF NOT EXISTS items (
                  id TEXT PRIMARY KEY, kind TEXT NOT NULL, agent TEXT NOT NULL, chat_id TEXT,
                  folder TEXT NOT NULL, title TEXT NOT NULL, question TEXT, details TEXT, prompt TEXT,
                  link TEXT, source TEXT NOT NULL, state TEXT NOT NULL, marker TEXT,
                  created_at REAL NOT NULL, updated_at REAL NOT NULL, closed_at REAL,
                  tool_name TEXT, subagent_id TEXT, visible_at REAL, whom TEXT)
                """)
            try db.run("""
                CREATE TABLE IF NOT EXISTS chats (
                  agent TEXT NOT NULL, chat_id TEXT NOT NULL, chat_name TEXT, folder TEXT NOT NULL,
                  turn_started_at REAL, last_event_at REAL NOT NULL, PRIMARY KEY (agent, chat_id))
                """)
            try db.run("PRAGMA user_version = 2")
        }
    }

    private func version() throws -> Double { try db.run("PRAGMA user_version").first?["user_version"]?.double ?? 0 }

    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try db.transaction(body)
    }

    // MARK: Adding

    /// Saves an item from the MCP tool. Its chat is not known yet; `attach` fills that in.
    public func add(_ draft: Draft, agent: Agent, folder: String) throws -> String {
        try insert(draft, agent: agent, chatID: nil, folder: folder.folderPath, source: .tool)
    }

    /// Saves a question or review from a hook, replacing the chat's current one.
    public func add(_ draft: Draft, chat: Chat) throws {
        try transaction {
            try clearOpen(slot(of: draft.kind), chat: chat)
            _ = try insert(draft, agent: chat.agent, chatID: chat.id, folder: chat.folder, source: .hook)
        }
    }

    /// Links an item to the chat it came from and applies the one-item-per-chat rules.
    public func attach(itemID: String, to chat: Chat) throws {
        try transaction {
            let match = try db.run(
                "SELECT kind, title, state FROM items WHERE id = ? AND agent = ? AND chat_id IS NULL",
                [.text(itemID), .text(chat.agent.rawValue)]).first
            guard let match, let kind = match["kind"]?.string.flatMap(Kind.init),
                  let title = match["title"]?.string else { return }

            var createdAt: Double?
            if match["state"]?.string != ItemState.open.rawValue {
                // Already closed by the user, so it takes nothing else's place.
            } else if kind == .todo {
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
                UPDATE items SET chat_id = ?, folder = coalesce(nullif(?, ''), folder), created_at = coalesce(?, created_at), updated_at = ?
                WHERE id = ?
                """, [.text(chat.id), .text(chat.folder), createdAt.map(Value.real) ?? .null,
                      .real(timestamp), .text(itemID)])
        }
    }

    // MARK: Changing

    /// Moves an item from one state to another, and says whether it did.
    /// It does nothing if the item is no longer in `from`, for example because the user has replied in the chat.
    @discardableResult
    public func move(_ itemID: String, from: ItemState, to state: ItemState, marker: String? = nil) throws -> Bool {
        let isClosed = state == .approved || state == .cleared
        return try !db.run("""
            UPDATE items SET state = ?, marker = ?, updated_at = ?, closed_at = ? WHERE id = ? AND state = ?
            RETURNING id
            """, [.text(state.rawValue), Value(marker), .real(timestamp),
                  isClosed ? .real(timestamp) : .null, .text(itemID), .text(from.rawValue)]).isEmpty
    }

    /// Clears the chat's open items of these kinds. To-dos are only ever closed by the user.
    public func clear(_ kinds: [Kind], chat: Chat) throws {
        try clearOpen(kinds.filter { $0 != .todo }, chat: chat)
    }

    /// Also forgets chats that have no items left and have been quiet as long.
    public func deleteOldItems() throws {
        let cutoff = Value.real(timestamp - Self.keepClosedItems)
        try transaction {
            try db.run("DELETE FROM items WHERE closed_at < ?", [cutoff])
            try db.run("""
                DELETE FROM chats WHERE last_event_at < ? AND NOT EXISTS (
                  SELECT 1 FROM items WHERE items.agent = chats.agent AND items.chat_id = chats.chat_id)
                """, [cutoff])
        }
    }

    // MARK: Reading

    /// What the note shows, in order.
    public func visibleItems() throws -> [Item] {
        let items = try select("""
            WHERE items.state IN ('open', 'continuing')
              AND (items.kind != 'permission' OR items.visible_at <= ?) ORDER BY items.created_at, items.rowid
            """, [.real(timestamp)])
        // A chat shows one permission request at a time, and it covers the chat's other status item.
        var asking = Set<String>()
        let oneEach = items.filter { $0.kind != .permission || asking.insert($0.chatKey).inserted }
        let order: [Kind] = [.permission, .question, .review, .todo]
        return oneEach
            .filter { [.permission, .todo].contains($0.kind) || !asking.contains($0.chatKey) }
            .sorted { (order.firstIndex(of: $0.kind)!, $0.createdAt) < (order.firstIndex(of: $1.kind)!, $1.createdAt) }
    }

    public func items(folder: String, state: ItemState? = nil) throws -> [Item] {
        let filter = state == nil ? "" : " AND items.state = ?"
        return try select("WHERE items.folder = ?\(filter) ORDER BY items.created_at",
                          [.text(folder.folderPath)] + (state.map { [.text($0.rawValue)] } ?? []))
    }

    public func item(_ id: String) throws -> Item? { try select("WHERE items.id = ?", [.text(id)]).first }

    /// The newest first, from every folder.
    func latestItems(state: ItemState, limit: Int) throws -> [Item] {
        try select("WHERE items.state = ? ORDER BY items.created_at DESC, items.rowid DESC LIMIT \(limit)", [.text(state.rawValue)])
    }

    /// The state of one item, or nil if the note has no item with that ID. Covered items count as they are.
    public func state(of itemID: String) throws -> ItemState? {
        try select("WHERE items.id = ?", [.text(itemID)]).first?.state
    }

    func hasItem(chat: Chat, kinds: [Kind], state: ItemState) throws -> Bool {
        try select("WHERE items.agent = ? AND items.chat_id = ? AND items.state = ?",
                   [.text(chat.agent.rawValue), .text(chat.id), .text(state.rawValue)])
            .contains { kinds.contains($0.kind) }
    }

    /// Whether the chat got a question or review since `date`, even one that is closed by now.
    func hasStatusItem(chat: Chat, since date: Double) throws -> Bool {
        try !db.run("""
            SELECT 1 FROM items WHERE agent = ? AND chat_id = ? AND kind IN ('question', 'review') AND created_at >= ?
            LIMIT 1
            """, [.text(chat.agent.rawValue), .text(chat.id), .real(date)]).isEmpty
    }

    // MARK: Helpers

    var timestamp: Double { now().timeIntervalSince1970 }

    /// Questions and reviews share one slot per chat. Permission requests are handled by `addPermission`.
    private func slot(of kind: Kind) -> [Kind] {
        switch kind {
        case .question, .review: [.question, .review]
        case .permission, .todo: []
        }
    }

    private func clearOpen(_ kinds: [Kind], chat: Chat) throws {
        for kind in kinds { try clearOpen(kind, chat: chat) }
    }

    func clearOpen(_ kind: Kind, chat: Chat, and condition: String = "1", _ values: [Value] = []) throws {
        try db.run("""
            UPDATE items SET state = 'cleared', updated_at = ?, closed_at = ?
            WHERE agent = ? AND chat_id = ? AND kind = ? AND state = 'open' AND \(condition)
            """, [.real(timestamp), .real(timestamp), .text(chat.agent.rawValue), .text(chat.id),
                  .text(kind.rawValue)] + values)
    }

    func insert(_ draft: Draft, agent: Agent, chatID: String?, folder: String, source: Source,
                tool: String? = nil, subagent: String? = nil, createdAt: Double? = nil,
                visibleAt: Double? = nil) throws -> String {
        let id = UUID().uuidString.lowercased()
        // A hook event without a folder takes the one already known for the chat.
        try db.run("""
            INSERT INTO items (id, kind, agent, chat_id, folder, title, question, details, prompt, link,
              source, state, created_at, updated_at, tool_name, subagent_id, visible_at, whom)
            VALUES (?, ?, ?, ?, coalesce(nullif(?, ''),
              (SELECT folder FROM chats WHERE agent = ? AND chat_id = ?), ''),
              ?, ?, ?, ?, ?, ?, 'open', ?, ?, ?, ?, ?, ?)
            """, [.text(id), .text(draft.kind.rawValue), .text(agent.rawValue), Value(chatID),
                  .text(folder), .text(agent.rawValue), Value(chatID),
                  .text(draft.title), Value(draft.question), Value(draft.details), Value(draft.prompt),
                  Value(draft.link), .text(source.rawValue), .real(createdAt ?? timestamp), .real(timestamp),
                  Value(tool), Value(subagent), visibleAt.map(Value.real) ?? .null, Value(draft.whom)])
        return id
    }

    func select(_ rest: String, _ values: [Value] = []) throws -> [Item] {
        try db.run("""
            SELECT items.*, chats.chat_name FROM items
            LEFT JOIN chats ON chats.agent = items.agent AND chats.chat_id = items.chat_id \(rest)
            """, values).compactMap(Item.init)
    }
}

extension Item {
    var chatKey: String { "\(agent) \(chatID ?? "")" }

    init?(_ row: [String: Value]) {
        guard let id = row["id"]?.string, let kind = row["kind"]?.string.flatMap(Kind.init),
              let agent = row["agent"]?.string.flatMap(Agent.init), let folder = row["folder"]?.string,
              let title = row["title"]?.string, let source = row["source"]?.string.flatMap(Source.init),
              let state = row["state"]?.string.flatMap(ItemState.init),
              let createdAt = row["created_at"]?.double else { return nil }
        self.init(id: id, kind: kind, agent: agent, chatID: row["chat_id"]?.string,
                  chatName: row["chat_name"]?.string, folder: folder, title: title,
                  question: row["question"]?.string, details: row["details"]?.string,
                  prompt: row["prompt"]?.string, link: row["link"]?.string, whom: row["whom"]?.string, source: source, state: state,
                  marker: row["marker"]?.string, createdAt: Date(timeIntervalSince1970: createdAt),
                  toolName: row["tool_name"]?.string)
    }
}
