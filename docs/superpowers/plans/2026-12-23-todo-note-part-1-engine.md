# Todo Note Part 1: Engine Implementation Plan

> Written when the app was still called Todo Note. It is now Sticky Notes MCP.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Claude Code and Codex can add items to a local database that knows which chat each item came from and clears items when they are dealt with.

**Architecture:** A Swift library (`TodoCore`) owns the database and every rule. A small command-line helper (`todo-note`) uses it in two modes: `mcp` answers an agent's tool calls, and `hook` receives an agent's events. Both write to one SQLite file, which the note app will read in part 2.

**Tech Stack:** Swift 6.4, Swift Package Manager, Swift Testing, the SQLite built into macOS. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-23-todo-note-design.md`

**Part 2** (the note window, Approve, Continue, and Connect agents) gets its own plan after this one, because the results of Task 1 decide parts of it.

## Changes made while building

Reviews changed three things after this plan was written. The code in the repository is correct where it differs from the listings below.

- **Task 2:** setting up a new database is retried for up to 1 second when it is busy.
- **Task 3:** the search for a chat's name goes further back in long transcripts instead of stopping at 256 KB.
- **Task 4:** `claimUnattachedItems` and its two tests are gone. The helper never guesses which chat an item came from.

## Global Constraints

- Targets macOS 26 or later. Personal use on one Mac.
- No network requests from the app or helper.
- Data: `~/Library/Application Support/TodoNote/items.sqlite`, WAL mode, permissions `0600`.
- Log: `~/Library/Logs/TodoNote/helper.log`. It holds event names and errors, not message text.
- Limits: title 80, question 300, details 4,000, prompt 8,000 characters. Longer text is shortened with an ellipsis, never rejected.
- Hooks always exit with success, print nothing, and stop after 2 seconds.
- Chat IDs must be valid UUIDs before they are used.
- A turn is long at 2 minutes. Permission items appear after 10 seconds. Closed items are deleted after 30 days.
- Tests set `TODO_NOTE_HOME` or use a temporary folder. They never touch the real note or the user's agent settings.
- End every commit message with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Running commands on this Mac

- The project path contains a space, so quote it: `cd "/path/to/Sticky-Notes-MCP"`.
- Claude Code's sandbox blocks writing to `.git` and Swift's build files here. `git` and `swift` commands need to run outside it, which asks for permission as usual.
- To save time, build once with `swift build --build-tests`, then run test groups with `swift test --skip-build --filter <name>`.

## Files

| File | Responsibility |
|---|---|
| `Package.swift` | Targets and platform |
| `Sources/TodoCore/Item.swift` | Item, chat, and draft types, and text limits |
| `Sources/TodoCore/Database.swift` | Thin wrapper around SQLite |
| `Sources/TodoCore/Store.swift` | Adding, attaching, clearing, and ordering items |
| `Sources/TodoCore/ChatName.swift` | Working out a chat's name |
| `Sources/TodoCore/Turns.swift` | When each chat's turn started, and claiming unattached items |
| `Sources/TodoCore/HookHandler.swift` | What each agent event does |
| `Sources/todo-note/MCPServer.swift` | MCP messages and the two tools |
| `Sources/todo-note/Log.swift` | The helper's log file |
| `Sources/todo-note/main.swift` | Choosing the mode |
| `Tests/TodoCoreTests/` and `Tests/HelperTests/` | Tests, one file per unit |

---

### Task 1: Experiments

Throwaway checks of how the agents really behave. Nothing here ships. Only the results are committed.

**Files:**
- Create: `.gitignore`
- Create: `docs/superpowers/specs/2026-12-23-experiment-results.md`
- Temporary: `/private/tmp/todo-note-exp/`

**Interfaces:**
- Consumes: nothing
- Produces: a results file that Task 6 and part 2 read

- [ ] **Step 1: Create a branch and ignore build output**

Create `.gitignore`:

```
.build/
.DS_Store
```

```bash
cd "/path/to/Sticky-Notes-MCP" && git switch -c part-1-engine
```

- [ ] **Step 2: Write the two throwaway scripts**

```bash
mkdir -p /private/tmp/todo-note-exp/project
```

Save as `/private/tmp/todo-note-exp/probe_mcp.py`:

```python
"""Throwaway MCP server: logs every message and returns a fixed item ID."""
import json, sys

log = sys.argv[1]
receipt = "Added to the note. [todo-note-item:33333333-3333-4333-8333-333333333333]"
schema = {"type": "object", "properties": {k: {"type": "string"} for k in ("kind", "title", "folder")}}
tool = {"name": "add_item", "description": "Add an item to the user's note.", "inputSchema": schema,
        "annotations": {"readOnlyHint": False, "destructiveHint": False, "openWorldHint": False}}

for line in sys.stdin:
    with open(log, "a") as file:
        file.write(line)
    message = json.loads(line)
    if "id" not in message:
        continue
    results = {
        "initialize": lambda: {"protocolVersion": message["params"]["protocolVersion"], "capabilities": {"tools": {}},
                               "serverInfo": {"name": "probe", "version": "0"}},
        "tools/list": lambda: {"tools": [tool]},
        "tools/call": lambda: {"content": [{"type": "text", "text": receipt}], "isError": False},
    }
    result = results.get(message["method"], dict)()
    print(json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}), flush=True)
```

Save as `/private/tmp/todo-note-exp/log_hook.sh`, then run `chmod +x /private/tmp/todo-note-exp/log_hook.sh`:

```sh
#!/bin/sh
# Throwaway hook: appends the event to the log file given as the first argument.
{ cat; echo; } >> "$1"
```

- [ ] **Step 3: Run Claude Code with the probe**

Save as `/private/tmp/todo-note-exp/claude-mcp.json`:

```json
{"mcpServers": {"todo-note": {"command": "python3", "args": ["/private/tmp/todo-note-exp/probe_mcp.py", "/private/tmp/todo-note-exp/claude-mcp.log"]}}}
```

Save as `/private/tmp/todo-note-exp/claude-settings.json`:

```json
{"hooks": {
  "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "/private/tmp/todo-note-exp/log_hook.sh /private/tmp/todo-note-exp/claude-hooks.log"}]}],
  "PostToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "/private/tmp/todo-note-exp/log_hook.sh /private/tmp/todo-note-exp/claude-hooks.log"}]}],
  "Stop": [{"hooks": [{"type": "command", "command": "/private/tmp/todo-note-exp/log_hook.sh /private/tmp/todo-note-exp/claude-hooks.log"}]}]
}}
```

```bash
cd /private/tmp/todo-note-exp/project && claude -p "Call the add_item tool once with kind review, title Probe, and folder /private/tmp/todo-note-exp/project. Then reply with the word done." --settings ../claude-settings.json --strict-mcp-config --mcp-config ../claude-mcp.json --allowedTools mcp__todo-note__add_item --output-format json > ../claude-result.json
```

```bash
python3 -c "
import json
for l in open('/private/tmp/todo-note-exp/claude-hooks.log'):
    if l.strip():
        e = json.loads(l); print(e['hook_event_name'], e['session_id'], 'todo-note-item' in json.dumps(e.get('tool_response')))"
```

Expected: `UserPromptSubmit`, `PostToolUse` ending in `True`, and `Stop`, all with the same session ID.

- [ ] **Step 4: Run Codex with the probe (experiment 1)**

`--dangerously-bypass-hook-trust` runs every enabled hook without the usual review, so first check that the probe's would be the only ones:

```bash
ls ~/.codex/hooks.json 2>/dev/null; grep -n "hooks" ~/.codex/config.toml
```

If either prints a hook you did not add, do not use the flag. Leave it out below, open `codex` in the project folder, and ask the user to approve the probe's hooks with `/hooks`.

```bash
cd /private/tmp/todo-note-exp/project && H='[{hooks=[{type="command",command="/private/tmp/todo-note-exp/log_hook.sh /private/tmp/todo-note-exp/codex-hooks.log"}]}]' && codex exec --skip-git-repo-check -s read-only --dangerously-bypass-hook-trust -c 'mcp_servers.todo-note.command="python3"' -c 'mcp_servers.todo-note.args=["/private/tmp/todo-note-exp/probe_mcp.py","/private/tmp/todo-note-exp/codex-mcp.log"]' -c "hooks.UserPromptSubmit=$H" -c "hooks.PostToolUse=$H" -c "hooks.Stop=$H" "Call the add_item tool once with kind review, title Probe, and folder /private/tmp/todo-note-exp/project. Then reply with the word done."
```

Run the Python check from Step 3 on `codex-hooks.log`. Expected: the same three events. Record:
- whether `PostToolUse` contains the item marker (experiment 1)
- whether Codex blocked the tool call or asked for approval
- the exact `tool_name`

- [ ] **Step 5: Check the Codex link (experiment 2)**

Ask the user to run this with the session ID from Step 4, and to say whether that exact chat opened:

```bash
open "codex://threads/SESSION_ID"
```

- [ ] **Step 6: Check the desktop apps (experiment 3)**

This briefly changes the user's own agent settings, so **ask the user before running it**. Show them these two commands and the undo commands below.

```bash
claude mcp add --scope user todo-note-probe -- python3 /private/tmp/todo-note-exp/probe_mcp.py /private/tmp/todo-note-exp/desktop-claude.log
```

```bash
codex mcp add todo-note-probe -- python3 /private/tmp/todo-note-exp/probe_mcp.py /private/tmp/todo-note-exp/desktop-codex.log
```

Copy `claude-settings.json` to `project/.claude/settings.json` so its hooks load for that folder. Ask the user to restart both apps, open the folder `/private/tmp/todo-note-exp/project` in each, and send: "Call the add_item tool from todo-note-probe once with kind review, title Probe, and folder /private/tmp/todo-note-exp/project."

Record whether each `desktop-*.log` contains `tools/call`, and whether `claude-hooks.log` gained events with a new session ID. Codex desktop hooks need the user's approval in the app, so they are tested when connecting in part 2.

Undo:

```bash
claude mcp remove --scope user todo-note-probe
```

```bash
codex mcp remove todo-note-probe
```

- [ ] **Step 7: Continue a chat that is open (experiment 4)**

With the Step 6 chats still open in both apps, run these with each chat's ID:

```bash
cd /private/tmp/todo-note-exp/project && claude -p "Reply with the word continued." --resume CLAUDE_SESSION_ID --output-format json
```

```bash
cd /private/tmp/todo-note-exp/project && codex exec resume --skip-git-repo-check CODEX_SESSION_ID "Reply with the word continued."
```

Record whether each succeeded, whether Claude returned the same `session_id`, and, after the user sends one more message in each app, whether the chat still works and remembers the word "continued."

- [ ] **Step 8: Write up the results and commit**

Create `docs/superpowers/specs/2026-12-23-experiment-results.md` with one row per experiment and these columns: question, result (works, partly, or doesn't), what was seen, and what it means for the design. Use the fallbacks in the spec's "Test before building" table. If experiment 3 fails for an app, stop and tell the user before going on. If anything contradicts the spec, update the spec in the same commit.

```bash
rm -r /private/tmp/todo-note-exp && cd "/path/to/Sticky-Notes-MCP" && git add .gitignore docs && git commit -m "docs: record agent experiments" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 2: Items and their rules

**Files:**
- Create: `Package.swift`, `Sources/TodoCore/Item.swift`, `Sources/TodoCore/Database.swift`, `Sources/TodoCore/Store.swift`
- Test: `Tests/TodoCoreTests/Support.swift`, `Tests/TodoCoreTests/StoreTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `Agent` (`.claude`, `.codex`), `Kind` (`.permission`, `.question`, `.review`, `.todo`), `ItemState` (`.open`, `.continuing`, `.approved`, `.cleared`)
  - `Chat(agent:id:folder:)`, which is nil unless `id` is a UUID
  - `Draft(kind:title:question:details:prompt:link:)` and `Item`
  - `Store(folder: URL, now: () -> Date)`
  - `add(_: Draft, agent:, folder:) throws -> String` and `add(_: Draft, chat:) throws`
  - `attach(itemID:, to: Chat)`, `clear(_: [Kind], chat:)`, `setState(_:, itemID:, marker:)`, `deleteOldItems()`
  - `visibleItems() -> [Item]`, `items(folder:, state:) -> [Item]`, `hasItem(chat:, kinds:, state:) -> Bool`
  - Internal: `db.run(_:_:)`, `db.transaction(_:)`, `timestamp`

- [ ] **Step 1: Create the package**

Create `Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoNote",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
    ],
    targets: [
        .target(name: "TodoCore"),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
    ]
)
```

- [ ] **Step 2: Write the failing tests**

Create `Tests/TodoCoreTests/Support.swift`:

```swift
import Foundation
@testable import TodoCore

let chatA = Chat(agent: .claude, id: "11111111-1111-4111-8111-111111111111", folder: "/work/site")!
let chatB = Chat(agent: .claude, id: "22222222-2222-4222-8222-222222222222", folder: "/work/site")!

/// A store in a temporary folder with a clock the test controls.
final class Note {
    let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var store: Store!

    init() throws { store = try Store(folder: folder, now: { [unowned self] in time }) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func wait(_ seconds: TimeInterval) { time += seconds }
    func titles() throws -> [String] { try store.visibleItems().map(\.title) }

    func addFromTool(_ kind: Kind, _ title: String, to chat: Chat) throws {
        let id = try store.add(Draft(kind: kind, title: title, question: "OK?"), agent: chat.agent, folder: chat.folder)
        try store.attach(itemID: id, to: chat)
    }
}
```

Create `Tests/TodoCoreTests/StoreTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoCore

struct StoreTests {
    @Test func savesAndReadsBackAnItem() throws {
        let note = try Note()
        let id = try note.store.add(
            Draft(kind: .todo, title: "Create proposal", details: "For Acme", prompt: "Write it", link: "/tmp/a.md"),
            agent: .codex, folder: "/work/site")
        let item = try #require(try note.store.items(folder: "/work/site").first)
        #expect(item.id == id)
        #expect(item.agent == .codex)
        #expect(item.kind == .todo)
        #expect(item.details == "For Acme")
        #expect(item.prompt == "Write it")
        #expect(item.link == "/tmp/a.md")
        #expect(item.state == .open)
        #expect(item.chatID == nil)
    }

    @Test func shortensLongTextInsteadOfRejectingIt() {
        let long = String(repeating: "a", count: 9_000)
        let draft = Draft(kind: .question, title: long, question: long, details: long, prompt: long)
        #expect(draft.title.count == 80)
        #expect(draft.question?.count == 300)
        #expect(draft.details?.count == 4_000)
        #expect(draft.prompt?.count == 8_000)
        #expect(draft.title.hasSuffix("…"))
        #expect(Draft(kind: .todo, title: "Two\nlines").title == "Two lines")
    }

    @Test func rejectsChatIDsThatAreNotUUIDs() {
        #expect(Chat(agent: .claude, id: "abc; rm -rf /", folder: "/") == nil)
    }

    @Test func databaseIsPrivateToTheUser() throws {
        let note = try Note()
        let path = note.folder.appending(path: "items.sqlite").path
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func newerStatusItemReplacesTheChatsOlderOne() throws {
        let note = try Note()
        try note.addFromTool(.review, "First", to: chatA)
        try note.addFromTool(.review, "Other chat", to: chatB)
        note.wait(1)
        try note.addFromTool(.question, "Second", to: chatA)
        #expect(try note.titles() == ["Second", "Other chat"])
    }

    @Test func toDosAreKeptSeparateAndSameTitleUpdates() throws {
        let note = try Note()
        try note.addFromTool(.review, "Review", to: chatA)
        try note.addFromTool(.todo, "Create proposal", to: chatA)
        note.wait(1)
        try note.addFromTool(.todo, "Send invoice", to: chatA)
        note.wait(1)
        try note.addFromTool(.todo, "create proposal", to: chatA)
        #expect(try note.titles() == ["Review", "create proposal", "Send invoice"])
    }

    @Test func ordersByKindThenOldestFirst() throws {
        let note = try Note()
        for (kind, title) in [(Kind.todo, "Todo"), (.review, "Review 1"), (.review, "Review 2"), (.question, "Question")] {
            _ = try note.store.add(Draft(kind: kind, title: title), agent: .claude, folder: "/work")
            note.wait(1)
        }
        #expect(try note.titles() == ["Question", "Review 1", "Review 2", "Todo"])
    }

    @Test func approvedItemsLeaveTheNoteAndAreDeletedAfter30Days() throws {
        let note = try Note()
        let id = try note.store.add(Draft(kind: .todo, title: "Old"), agent: .claude, folder: "/work")
        try note.store.setState(.approved, itemID: id)
        #expect(try note.titles().isEmpty)
        #expect(try note.store.items(folder: "/work", state: .approved).count == 1)

        note.wait(29 * 86_400)
        try note.store.deleteOldItems()
        #expect(try note.store.items(folder: "/work").count == 1)
        note.wait(2 * 86_400)
        try note.store.deleteOldItems()
        #expect(try note.store.items(folder: "/work").isEmpty)
    }

    @Test func reopeningAnItemPutsItBack() throws {
        let note = try Note()
        let id = try note.store.add(Draft(kind: .todo, title: "Undo me"), agent: .claude, folder: "/work")
        try note.store.setState(.approved, itemID: id)
        try note.store.setState(.open, itemID: id, marker: "Couldn't continue")
        #expect(try note.store.visibleItems().first?.marker == "Couldn't continue")
    }
}
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `swift test`
Expected: FAIL. `Sources/TodoCore` does not exist yet.

- [ ] **Step 4: Write the item types**

Create `Sources/TodoCore/Item.swift`:

```swift
import Foundation

public enum Agent: String, Sendable { case claude, codex }

public enum Kind: String, Sendable { case permission, question, review, todo }

public enum Source: String, Sendable { case tool, hook }

public enum ItemState: String, Sendable { case open, continuing, approved, cleared }

public struct Chat: Equatable, Sendable {
    public let agent: Agent
    public let id: String
    public let folder: String

    /// Returns nil unless `id` is a UUID, because the ID is later used in links and commands.
    public init?(agent: Agent, id: String, folder: String) {
        guard UUID(uuidString: id) != nil else { return nil }
        self.agent = agent
        self.id = id.lowercased()
        self.folder = folder
    }
}

/// What an agent sends. Text is shortened to the limits, never rejected.
public struct Draft: Sendable {
    public let kind: Kind
    public let title: String
    public let question: String?
    public let details: String?
    public let prompt: String?
    public let link: String?

    public init(kind: Kind, title: String, question: String? = nil, details: String? = nil,
                prompt: String? = nil, link: String? = nil) {
        self.kind = kind
        self.title = title.singleLine.limited(to: 80)
        self.question = question?.limited(to: 300)
        self.details = details?.limited(to: 4_000)
        self.prompt = prompt?.limited(to: 8_000)
        self.link = link
    }
}

public struct Item: Equatable, Sendable {
    public let id: String
    public let kind: Kind
    public let agent: Agent
    public let chatID: String?
    public let chatName: String?
    public let folder: String
    public let title: String
    public let question: String?
    public let details: String?
    public let prompt: String?
    public let link: String?
    public let source: Source
    public let state: ItemState
    public let marker: String?
    public let createdAt: Date
}

extension String {
    func limited(to count: Int) -> String {
        self.count <= count ? self : String(prefix(count - 1)) + "…"
    }

    var singleLine: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
```

- [ ] **Step 5: Write the database wrapper**

Create `Sources/TodoCore/Database.swift`:

```swift
import Foundation
import SQLite3

public struct DatabaseError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite error \(code): \(message)" }
}

enum Value: Equatable {
    case text(String), real(Double), null

    init(_ string: String?) { self = string.map(Value.text) ?? .null }

    var string: String? { if case .text(let value) = self { value } else { nil } }
    var double: Double? { if case .real(let value) = self { value } else { nil } }
}

final class Database {
    private let handle: OpaquePointer

    init(path: String) throws {
        var opened: OpaquePointer?
        let code = sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK, let opened else {
            sqlite3_close_v2(opened)
            throw DatabaseError(code: code, message: "cannot open the database")
        }
        handle = opened
        sqlite3_busy_timeout(handle, 1_000)
    }

    deinit { sqlite3_close_v2(handle) }

    @discardableResult
    func run(_ sql: String, _ values: [Value] = []) throws -> [[String: Value]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw lastError }
        defer { sqlite3_finalize(statement) }

        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, position, text, -1, copy)
            case .real(let number): sqlite3_bind_double(statement, position, number)
            case .null: sqlite3_bind_null(statement, position)
            }
        }

        var rows: [[String: Value]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW: rows.append(row(of: statement))
            default: throw lastError
            }
        }
    }

    /// Takes the write lock first, so two helpers cannot interleave a read and a write.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    private func row(of statement: OpaquePointer?) -> [String: Value] {
        var row: [String: Value] = [:]
        for column in 0..<sqlite3_column_count(statement) {
            let name = String(cString: sqlite3_column_name(statement, column))
            switch sqlite3_column_type(statement, column) {
            case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(statement, column)))
            case SQLITE_INTEGER, SQLITE_FLOAT: row[name] = .real(sqlite3_column_double(statement, column))
            default: row[name] = .null
            }
        }
        return row
    }

    private var lastError: DatabaseError {
        DatabaseError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }
}
```

- [ ] **Step 6: Write the store**

Create `Sources/TodoCore/Store.swift`:

```swift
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
        try db.run("PRAGMA journal_mode=WAL")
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
        try insert(draft, agent: agent, chatID: nil, folder: folder, source: .tool)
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
                          [.text(folder)] + (state.map { [.text($0.rawValue)] } ?? []))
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
```

- [ ] **Step 7: Run the tests to see them pass**

Run: `swift test`
Expected: PASS, 9 tests.

- [ ] **Step 8: Commit**

```bash
git add Package.swift Sources Tests && git commit -m "feat: store items and apply the one-per-chat rules" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 3: Chat names

**Files:**
- Create: `Sources/TodoCore/ChatName.swift`
- Test: `Tests/TodoCoreTests/ChatNameTests.swift`

**Interfaces:**
- Consumes: `String.singleLine` and `String.limited(to:)` from Task 2
- Produces: `ChatName.fromClaudeTranscript(at: String) -> String?` and `ChatName.fallback(folder:, prompt:) -> String`

- [ ] **Step 1: Write the failing tests**

Create `Tests/TodoCoreTests/ChatNameTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoCore

struct ChatNameTests {
    func transcript(_ lines: [String]) throws -> String {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        return file.path
    }

    @Test func readsTheLatestName() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"Old name"}"#,
            #"{"type":"custom-title","customTitle":"Landing page"}"#,
            #"{"type":"user","message":"hi"}"#,
        ])
        #expect(ChatName.fromClaudeTranscript(at: path) == "Landing page")
    }

    @Test func readsTheNameAtTheEndOfAVeryLongTranscript() throws {
        let filler = String(repeating: "x", count: 400_000)
        let path = try transcript([filler, #"{"type":"custom-title","customTitle":"Late"}"#])
        #expect(ChatName.fromClaudeTranscript(at: path) == "Late")
    }

    @Test func returnsNothingForMissingOrUnexpectedFiles() throws {
        #expect(ChatName.fromClaudeTranscript(at: "/does/not/exist") == nil)
        #expect(ChatName.fromClaudeTranscript(at: try transcript(["garbage", "{}"])) == nil)
    }

    @Test func fallsBackToFolderAndPrompt() {
        #expect(ChatName.fallback(folder: "/work/site", prompt: "Fix  the\nlogin") == "site: Fix the login")
    }
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `swift test --filter ChatNameTests`
Expected: FAIL with "cannot find 'ChatName' in scope".

- [ ] **Step 3: Write the code**

Create `Sources/TodoCore/ChatName.swift`:

```swift
import Foundation

public enum ChatName {
    /// Claude Code writes the session's name into its transcript. The format is undocumented,
    /// so anything unexpected returns nil and the caller uses `fallback`.
    public static func fromClaudeTranscript(at path: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        // Names repeat through the file, so the end is enough even for a very long chat.
        let tail: UInt64 = 256 * 1024
        guard let size = try? file.seekToEnd(), (try? file.seek(toOffset: size > tail ? size - tail : 0)) != nil,
              let data = try? file.readToEnd() else { return nil }
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  record["type"] as? String == "custom-title",
                  let title = record["customTitle"] as? String, !title.isEmpty else { continue }
            return title.singleLine.limited(to: 80)
        }
        return nil
    }

    public static func fallback(folder: String, prompt: String) -> String {
        "\(URL(filePath: folder).lastPathComponent): \(prompt.singleLine.limited(to: 40))"
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `swift test --filter ChatNameTests`
Expected: PASS, 4 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources Tests && git commit -m "feat: work out chat names" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 4: Agent events

**Files:**
- Create: `Sources/TodoCore/Turns.swift`, `Sources/TodoCore/HookHandler.swift`
- Modify: `Tests/TodoCoreTests/Support.swift`
- Test: `Tests/TodoCoreTests/HookTests.swift`

**Interfaces:**
- Consumes: `Store`, `Chat`, and `Draft` from Task 2; `ChatName` from Task 3
- Produces:
  - `HookHandler(store:, agent:)`, `handle(_: Data) throws`, and `HookHandler.receipt(for: String) -> String`
  - `HookError`
  - On `Store`: `startTurn(chat:, name:)`, `endTurn(chat:) -> TimeInterval?`, `rename(chat:, to:)`, `claimUnattachedItems(chat:)`

- [ ] **Step 1: Let tests send events**

Replace `Tests/TodoCoreTests/Support.swift` with:

```swift
import Foundation
@testable import TodoCore

let chatA = Chat(agent: .claude, id: "11111111-1111-4111-8111-111111111111", folder: "/work/site")!
let chatB = Chat(agent: .claude, id: "22222222-2222-4222-8222-222222222222", folder: "/work/site")!

/// A store in a temporary folder with a clock the test controls.
final class Note {
    let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var store: Store!

    init() throws { store = try Store(folder: folder, now: { [unowned self] in time }) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func wait(_ seconds: TimeInterval) { time += seconds }
    func titles() throws -> [String] { try store.visibleItems().map(\.title) }

    func addFromTool(_ kind: Kind, _ title: String, to chat: Chat) throws {
        let id = try store.add(Draft(kind: kind, title: title, question: "OK?"), agent: chat.agent, folder: chat.folder)
        try store.attach(itemID: id, to: chat)
    }

    func hook(_ name: String, _ fields: [String: Any] = [:], chat: Chat = chatA) throws {
        let event = fields.merging(["hook_event_name": name, "session_id": chat.id, "cwd": chat.folder]) { $1 }
        try HookHandler(store: store, agent: chat.agent).handle(JSONSerialization.data(withJSONObject: event))
    }
}
```

- [ ] **Step 2: Write the failing tests**

Create `Tests/TodoCoreTests/HookTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoCore

struct HookTests {
    func result(_ id: String) -> [String: Any] {
        ["content": [["type": "text", "text": HookHandler.receipt(for: id)]]]
    }

    @Test func attachesAnItemToTheChatThatAddedIt() throws {
        let note = try Note()
        let id = try note.store.add(Draft(kind: .review, title: "Check"), agent: .claude, folder: "/elsewhere")
        try note.hook("PostToolUse", ["tool_name": "mcp__todo-note__add_item", "tool_response": result(id)])
        let item = try #require(try note.store.visibleItems().first)
        #expect(item.chatID == chatA.id)
        #expect(item.folder == chatA.folder)
    }

    @Test func findsTheItemIDInAnyResultShape() {
        let id = "33333333-3333-4333-8333-333333333333"
        #expect(HookHandler.itemID(in: result(id)) == id)
        #expect(HookHandler.itemID(in: HookHandler.receipt(for: id)) == id)
        #expect(HookHandler.itemID(in: [["text": HookHandler.receipt(for: id)]]) == id)
        #expect(HookHandler.itemID(in: "nothing here") == nil)
        #expect(HookHandler.itemID(in: nil) == nil)
    }

    @Test func replyingInTheChatClearsItsStatusItemButNotToDos() throws {
        let note = try Note()
        try note.addFromTool(.question, "Send it?", to: chatA)
        try note.addFromTool(.todo, "Create proposal", to: chatA)
        try note.addFromTool(.review, "Other", to: chatB)
        try note.hook("UserPromptSubmit", ["prompt": "yes"])
        #expect(try note.titles() == ["Other", "Create proposal"])
    }

    @Test func permissionWaitsTenSecondsThenCoversTheChatsOtherItem() throws {
        let note = try Note()
        try note.addFromTool(.review, "Check the page", to: chatA)
        try note.hook("PermissionRequest", ["tool_name": "Bash"])
        note.wait(9)
        #expect(try note.titles() == ["Check the page"])
        note.wait(1)
        #expect(try note.titles() == ["Allow Bash?"])
        try note.hook("PostToolUse", ["tool_name": "Bash", "tool_response": "done"])
        #expect(try note.titles() == ["Check the page"])
    }

    @Test func ignoresPermissionRequestsForItsOwnTools() throws {
        let note = try Note()
        try note.hook("PermissionRequest", ["tool_name": "mcp__todo-note__add_item"])
        note.wait(60)
        #expect(try note.titles().isEmpty)
    }

    @Test(arguments: [(119.0, 0), (120.0, 1)])
    func onlyLongTurnsAddAReview(seconds: Double, expected: Int) throws {
        let note = try Note()
        try note.hook("UserPromptSubmit", ["prompt": "Fix the login"])
        note.wait(seconds)
        try note.hook("Stop", ["last_assistant_message": "Fixed the login.\nDetails follow."])
        let items = try note.store.visibleItems()
        #expect(items.count == expected)
        if let item = items.first {
            #expect(item.title == "Fixed the login.")
            #expect(item.details == "Fixed the login.\nDetails follow.")
            #expect(item.source == .hook)
        }
    }

    @Test func longTurnKeepsTheAgentsOwnItem() throws {
        let note = try Note()
        try note.hook("UserPromptSubmit", ["prompt": "Fix the login"])
        note.wait(300)
        try note.addFromTool(.question, "Deploy now?", to: chatA)
        try note.hook("Stop", ["last_assistant_message": "Ready."])
        #expect(try note.titles() == ["Deploy now?"])
    }

    @Test func stopClaimsAnUnattachedItemWhenOneChatIsActive() throws {
        let note = try Note()
        try note.hook("UserPromptSubmit", ["prompt": "Go"])
        _ = try note.store.add(Draft(kind: .review, title: "Check"), agent: .claude, folder: chatA.folder)
        try note.hook("Stop")
        #expect(try note.store.visibleItems().first?.chatID == chatA.id)
    }

    @Test func stopDoesNotGuessWhenTwoChatsAreActive() throws {
        let note = try Note()
        try note.hook("UserPromptSubmit", ["prompt": "Go"])
        try note.hook("UserPromptSubmit", ["prompt": "Go"], chat: chatB)
        _ = try note.store.add(Draft(kind: .review, title: "Check"), agent: .claude, folder: chatA.folder)
        try note.hook("Stop")
        #expect(try note.store.visibleItems().first?.chatID == nil)
    }

    @Test func leavesAChatAloneWhileTheAppIsContinuingIt() throws {
        let note = try Note()
        try note.addFromTool(.question, "Send it?", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        try note.store.setState(.continuing, itemID: id)
        try note.hook("UserPromptSubmit", ["prompt": "Approved"])
        note.wait(600)
        try note.hook("Stop", ["last_assistant_message": "Sent."])
        #expect(try note.store.visibleItems().map(\.state) == [.continuing])
    }

    @Test func itemsShowTheirChatsName() throws {
        let note = try Note()
        let transcript = note.folder.appending(path: "chat.jsonl")
        try #"{"type":"custom-title","customTitle":"Landing page"}"#
            .write(to: transcript, atomically: true, encoding: .utf8)
        try note.hook("UserPromptSubmit", ["prompt": "Go", "transcript_path": transcript.path])
        try note.addFromTool(.review, "Check", to: chatA)
        #expect(try note.store.visibleItems().first?.chatName == "Landing page")
    }

    @Test(arguments: ["", "not json", "[]", #"{"hook_event_name":"Stop"}"#, #"{"hook_event_name":"Stop","session_id":"thr_1"}"#])
    func rejectsEventsItCannotUse(input: String) throws {
        let note = try Note()
        #expect(throws: HookError.self) {
            try HookHandler(store: note.store, agent: .codex).handle(Data(input.utf8))
        }
    }
}
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `swift test --filter HookTests`
Expected: FAIL with "cannot find 'HookHandler' in scope".

- [ ] **Step 4: Track turns**

Create `Sources/TodoCore/Turns.swift`:

```swift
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

    /// Attaches items whose own hook never arrived, but only when no other chat could have added them.
    public func claimUnattachedItems(chat: Chat) throws {
        let active = try db.run("""
            SELECT chat_id, turn_started_at FROM chats
            WHERE agent = ? AND folder = ? AND turn_started_at IS NOT NULL
            """, [.text(chat.agent.rawValue), .text(chat.folder)])
        guard active.count == 1, active[0]["chat_id"]?.string == chat.id,
              let started = active[0]["turn_started_at"]?.double else { return }
        let unattached = try db.run("""
            SELECT id FROM items WHERE agent = ? AND folder = ? AND chat_id IS NULL AND state = 'open'
              AND created_at >= ? ORDER BY created_at
            """, [.text(chat.agent.rawValue), .text(chat.folder), .real(started)])
        for id in unattached.compactMap({ $0["id"]?.string }) { try attach(itemID: id, to: chat) }
    }
}
```

- [ ] **Step 5: Handle events**

If Task 1 found a different Codex `tool_name`, adjust `isOwnTool` and add that name to the `ignoresPermissionRequestsForItsOwnTools` test.

Create `Sources/TodoCore/HookHandler.swift`:

```swift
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
```

- [ ] **Step 6: Run all the tests to see them pass**

Run: `swift test`
Expected: PASS, 25 tests.

- [ ] **Step 7: Commit**

```bash
git add Sources Tests && git commit -m "feat: turn agent events into note changes" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 5: The helper

**Files:**
- Modify: `Package.swift`
- Create: `Sources/todo-note/MCPServer.swift`, `Sources/todo-note/Log.swift`, `Sources/todo-note/main.swift`
- Test: `Tests/HelperTests/MCPServerTests.swift`, `Tests/HelperTests/HelperProcessTests.swift`

**Interfaces:**
- Consumes: `Store`, `Draft`, `Kind`, and `ItemState` from Task 2; `HookHandler` from Task 4
- Produces: the `todo-note` program, run as `todo-note mcp claude|codex` or `todo-note hook claude|codex`. `TODO_NOTE_HOME` moves its data and log into one folder.

- [ ] **Step 1: Add the helper to the package**

Replace `Package.swift` with:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoNote",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
        .executable(name: "todo-note", targets: ["todo-note"]),
    ],
    targets: [
        .target(name: "TodoCore"),
        .executableTarget(name: "todo-note", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
        .testTarget(name: "HelperTests", dependencies: ["todo-note", "TodoCore"]),
    ]
)
```

- [ ] **Step 2: Write the failing tests**

Create `Tests/HelperTests/MCPServerTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import todo_note

struct MCPServerTests {
    let store: Store
    let server: MCPServer

    init() throws {
        store = try Store(folder: FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)"))
        server = MCPServer(store: store, agent: .codex)
    }

    func send(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        let message: [String: Any] = ["jsonrpc": "2.0", "id": 7, "method": method, "params": params]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
        let reply = try #require(server.respond(to: line))
        #expect(!reply.contains("\n"))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        #expect(object["id"] as? Int == 7)
        return object
    }

    func call(_ tool: String, _ arguments: [String: Any]) throws -> (text: String, isError: Bool) {
        let result = try #require(try send("tools/call", ["name": tool, "arguments": arguments])["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (try #require(content.first?["text"] as? String), try #require(result["isError"] as? Bool))
    }

    @Test func introducesItself() throws {
        let result = try #require(try send("initialize", ["protocolVersion": "2025-11-25"])["result"] as? [String: Any])
        #expect(result["protocolVersion"] as? String == "2025-11-25")
        #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "todo-note")
        #expect(MCPServer.instructions.count <= 512)
    }

    @Test func listsItsTwoTools() throws {
        let result = try #require(try send("tools/list")["result"] as? [String: Any])
        let tools = try #require(result["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ["add_item", "list_items"])
    }

    @Test func addsAndListsAnItem() throws {
        let added = try call("add_item", ["kind": "question", "title": "Send proposal", "folder": "/work",
                                          "question": "Send it to Acme?"])
        #expect(!added.isError)
        let item = try #require(try store.visibleItems().first)
        #expect(added.text == HookHandler.receipt(for: item.id))
        #expect(item.question == "Send it to Acme?")

        try store.setState(.approved, itemID: item.id)
        #expect(try call("list_items", ["folder": "/work", "state": "approved"]).text.contains("Send proposal"))
        #expect(try call("list_items", ["folder": "/other"]).text == "[]")
    }

    @Test func explainsWhatIsMissing() throws {
        #expect(try call("add_item", ["kind": "review", "title": "x"]).isError)
        #expect(try call("add_item", ["kind": "review", "title": "  ", "folder": "/work"]).isError)
        #expect(try call("add_item", ["kind": "permission", "title": "x", "folder": "/work"]).isError)
        #expect(try call("add_item", ["kind": "question", "title": "x", "folder": "/work"]).isError)
        #expect(try call("delete_everything", ["folder": "/work"]).isError)
        #expect(try store.visibleItems().isEmpty)
    }

    @Test func handlesOtherMessages() throws {
        #expect(server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server.respond(to: "not json")?.contains("-32700") == true)
        #expect((try send("resources/list")["error"] as? [String: Any])?["code"] as? Int == -32601)
        #expect(try send("ping")["result"] != nil)
    }
}
```

Create `Tests/HelperTests/HelperProcessTests.swift`:

```swift
import Foundation
import Testing
import TodoCore

private final class BundleMarker {}

/// Runs the built helper as an agent would.
struct HelperProcessTests {
    let home = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")

    /// SwiftPM builds the helper next to the test bundle.
    static let helper = Bundle(for: BundleMarker.self).bundleURL
        .deletingLastPathComponent().appending(path: "todo-note")

    func start(_ arguments: [String]) throws -> (process: Process, input: Pipe, output: Pipe) {
        let (process, input, output) = (Process(), Pipe(), Pipe())
        process.executableURL = Self.helper
        process.arguments = arguments
        process.environment = ["TODO_NOTE_HOME": home.path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        return (process, input, output)
    }

    func run(_ arguments: [String], input text: String) throws -> (status: Int32, output: String) {
        let (process, input, output) = try start(arguments)
        try input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test(arguments: ["", "not json", #"{"hook_event_name":"Stop","session_id":"nope"}"#,
                      #"{"hook_event_name":"Stop","session_id":"11111111-1111-4111-8111-111111111111","cwd":"/w"}"#])
    func hooksAlwaysSucceedAndPrintNothing(input: String) throws {
        let result = try run(["hook", "codex"], input: input)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    @Test func hookGivesUpAfterTwoSeconds() throws {
        let started = Date()
        let (process, input, _) = try start(["hook", "claude"])
        process.waitUntilExit()
        try input.fileHandleForWriting.close()
        #expect(process.terminationStatus == 0)
        #expect(Date().timeIntervalSince(started) < 4)
    }

    @Test func logNeverContainsMessageText() throws {
        _ = try run(["hook", "claude"], input: #"{"hook_event_name":"Stop","session_id":"x","last_assistant_message":"SECRET"}"#)
        let log = try String(contentsOf: home.appending(path: "helper.log"), encoding: .utf8)
        #expect(log.contains("valid session ID"))
        #expect(!log.contains("SECRET"))
    }

    @Test func tenHelpersWritingAtOnceLoseNothing() throws {
        let helpers = try (0..<10).map { _ in try start(["mcp", "codex"]) }
        for (index, helper) in helpers.enumerated() {
            for number in 0..<20 {
                let line = #"{"jsonrpc":"2.0","id":\#(number),"method":"tools/call","params":{"name":"add_item","arguments":{"kind":"todo","title":"\#(index)-\#(number)","folder":"/w"}}}"#
                try helper.input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
            }
        }
        for helper in helpers {
            try helper.input.fileHandleForWriting.close()
            let output = String(decoding: helper.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            helper.process.waitUntilExit()
            #expect(!output.contains(#""isError":true"#))
        }
        #expect(try Store(folder: home).items(folder: "/w").count == 200)
    }
}
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `swift test --filter HelperTests`
Expected: FAIL. `Sources/todo-note` does not exist yet.

- [ ] **Step 4: Write the MCP server**

Create `Sources/todo-note/MCPServer.swift`:

```swift
import Foundation
import TodoCore

/// A minimal MCP server: one JSON message per line in, at most one per line out.
struct MCPServer {
    let store: Store
    let agent: Agent

    static let instructions = """
        Todo Note is the user's sticky note. Call add_item when you finish work the user should check \
        (kind "review"), when you are blocked on an answer from the user (kind "question"), or when you find a \
        follow-up task for the user (kind "todo"). Do not add items for quick replies or routine steps. Use a \
        short, specific title. Always pass your working folder. Items clear themselves when the user replies.
        """

    func respond(to line: String) -> String? {
        guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return encode(["id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let id = message["id"], let method = message["method"] as? String else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            return encode(["id": id, "result": [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "todo-note", "version": "1.0.0"],
                "instructions": Self.instructions,
            ] as [String: Any]])
        case "ping":
            return encode(["id": id, "result": [String: Any]()])
        case "tools/list":
            return encode(["id": id, "result": ["tools": Self.tools]])
        case "tools/call":
            let (text, isError) = call(params["name"] as? String, params["arguments"] as? [String: Any] ?? [:])
            return encode(["id": id, "result": [
                "content": [["type": "text", "text": text]], "isError": isError,
            ] as [String: Any]])
        default:
            return encode(["id": id, "error": ["code": -32601, "message": "Unknown method \(method)"]])
        }
    }

    private func call(_ tool: String?, _ arguments: [String: Any]) -> (text: String, isError: Bool) {
        func text(_ key: String) -> String? {
            (arguments[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        guard let folder = text("folder") else { return ("folder is required: pass your working folder.", true) }
        do {
            switch tool {
            case "add_item":
                guard let kind = text("kind").flatMap(Kind.init), kind != .permission else {
                    return ("kind must be question, review, or todo.", true)
                }
                guard let title = text("title") else { return ("title is required.", true) }
                if kind == .question, text("question") == nil {
                    return ("question is required when kind is question.", true)
                }
                let draft = Draft(kind: kind, title: title, question: text("question"), details: text("details"),
                                  prompt: text("prompt"), link: text("link"))
                return (HookHandler.receipt(for: try store.add(draft, agent: agent, folder: folder)), false)
            case "list_items":
                let items = try store.items(folder: folder, state: text("state").flatMap(ItemState.init))
                let rows = items.map {
                    ["id": $0.id, "kind": $0.kind.rawValue, "title": $0.title, "state": $0.state.rawValue]
                }
                let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
                return (String(decoding: data, as: UTF8.self), false)
            default:
                return ("Unknown tool.", true)
            }
        } catch {
            return ("The note could not be updated: \(error)", true)
        }
    }

    private func encode(_ fields: [String: Any]) -> String? {
        let message = fields.merging(["jsonrpc": "2.0"]) { current, _ in current }
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: message, options: options))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func string(_ description: String, _ values: [String]? = nil) -> [String: Any] {
        var schema: [String: Any] = ["type": "string", "description": description]
        schema["enum"] = values
        return schema
    }

    private static var tools: [[String: Any]] {
        [
            [
                "name": "add_item",
                "description": "Add an item to the user's sticky note, or replace this chat's current one.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "kind": string("review: finished work to check. question: you need an answer. todo: a task for the user.",
                                       ["question", "review", "todo"]),
                        "title": string("Short and specific, up to 80 characters."),
                        "folder": string("Absolute path of your working folder."),
                        "question": string("The exact question to answer. Required for kind question."),
                        "details": string("Anything the user needs to know before deciding."),
                        "prompt": string("For a todo: a complete prompt an agent could run to do it."),
                        "link": string("A file path or https address with the result."),
                    ],
                    "required": ["kind", "title", "folder"],
                ] as [String: Any],
                "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false],
            ],
            [
                "name": "list_items",
                "description": "List this folder's items and their state. State approved means the user approved it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "folder": string("Absolute path of your working folder."),
                        "state": string("Only items in this state.", ["open", "continuing", "approved", "cleared"]),
                    ],
                    "required": ["folder"],
                ] as [String: Any],
                "annotations": ["readOnlyHint": true, "openWorldHint": false],
            ],
        ]
    }
}
```

- [ ] **Step 5: Write the log**

Create `Sources/todo-note/Log.swift`:

```swift
import Foundation

/// Records event names and errors only, never message text.
struct Log {
    let file: URL

    func write(_ message: String) {
        let line = Data("\(Date().ISO8601Format()) \(message)\n".utf8)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(file.path, O_CREAT | O_WRONLY | O_APPEND, 0o600)
        guard descriptor >= 0 else { return }
        _ = line.withUnsafeBytes { Foundation.write(descriptor, $0.baseAddress, $0.count) }
        close(descriptor)
    }
}
```

- [ ] **Step 6: Write the program**

Create `Sources/todo-note/main.swift`:

```swift
import Foundation
import TodoCore

// TODO_NOTE_HOME moves the data and log into one folder, so tests never touch the real note.
let home = ProcessInfo.processInfo.environment["TODO_NOTE_HOME"].map { URL(filePath: $0) }
let library = URL.libraryDirectory
let dataFolder = home ?? library.appending(path: "Application Support/TodoNote")
let log = Log(file: (home ?? library.appending(path: "Logs/TodoNote")).appending(path: "helper.log"))

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, let mode = arguments.first, let agent = arguments.last.flatMap(Agent.init),
      ["mcp", "hook"].contains(mode) else {
    FileHandle.standardError.write(Data("usage: todo-note mcp|hook claude|codex\n".utf8))
    exit(64)
}

if mode == "hook" {
    // A hook must never hold up or fail the agent: it gives up after 2 seconds and always succeeds.
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
        log.write("hook \(agent.rawValue): stopped after 2 seconds")
        _exit(0)
    }
    do {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        try HookHandler(store: Store(folder: dataFolder), agent: agent).handle(input)
    } catch {
        log.write("hook \(agent.rawValue): \(error)")
    }
    exit(0)
}

do {
    let store = try Store(folder: dataFolder)
    try store.deleteOldItems()
    let server = MCPServer(store: store, agent: agent)
    while let line = readLine() {
        guard let reply = server.respond(to: line) else { continue }
        FileHandle.standardOutput.write(Data((reply + "\n").utf8))
    }
} catch {
    log.write("mcp \(agent.rawValue): \(error)")
    exit(1)
}
```

- [ ] **Step 7: Run all the tests to see them pass**

Run: `swift test`
Expected: PASS, 25 tests in `TodoCoreTests` and 9 in `HelperTests`.

- [ ] **Step 8: Commit**

```bash
git add Package.swift Sources Tests && git commit -m "feat: add the helper agents talk to" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 6: Try it with the real agents

Uses the real helper with real chats, but temporary settings and a temporary database.

**Files:**
- Modify: `docs/superpowers/specs/2026-12-23-experiment-results.md`
- Temporary: `/private/tmp/todo-note-trial/`

**Interfaces:**
- Consumes: the `todo-note` program from Task 5 and the flags confirmed in Task 1
- Produces: evidence that part 2 can rely on the engine

- [ ] **Step 1: Build the helper and set up the trial**

```bash
cd "/path/to/Sticky-Notes-MCP" && swift build -c release --product todo-note && mkdir -p /private/tmp/todo-note-trial/project && cp "$(swift build -c release --show-bin-path)/todo-note" /private/tmp/todo-note-trial/
```

Save as `/private/tmp/todo-note-trial/claude-mcp.json`:

```json
{"mcpServers": {"todo-note": {"command": "/private/tmp/todo-note-trial/todo-note", "args": ["mcp", "claude"], "env": {"TODO_NOTE_HOME": "/private/tmp/todo-note-trial/home"}}}}
```

Save as `/private/tmp/todo-note-trial/claude-settings.json`:

```json
{"hooks": {
  "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "/usr/bin/env TODO_NOTE_HOME=/private/tmp/todo-note-trial/home /private/tmp/todo-note-trial/todo-note hook claude"}]}],
  "PostToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "/usr/bin/env TODO_NOTE_HOME=/private/tmp/todo-note-trial/home /private/tmp/todo-note-trial/todo-note hook claude"}]}],
  "Stop": [{"hooks": [{"type": "command", "command": "/usr/bin/env TODO_NOTE_HOME=/private/tmp/todo-note-trial/home /private/tmp/todo-note-trial/todo-note hook claude"}]}]
}}
```

- [ ] **Step 2: Claude adds an item without being told to**

```bash
cd /private/tmp/todo-note-trial/project && claude -p "Write a two-line welcome message to welcome.txt. I will need to check the wording before we use it." --settings ../claude-settings.json --strict-mcp-config --mcp-config ../claude-mcp.json --allowedTools mcp__todo-note Write --output-format json > ../claude-result.json
```

```bash
sqlite3 /private/tmp/todo-note-trial/home/items.sqlite "SELECT agent, kind, title, chat_id, state FROM items"
```

Expected: one open `claude|review` item about the welcome message. Its chat ID matches `session_id` in `claude-result.json`. If Claude adds nothing, improve the wording of `MCPServer.instructions` (512 characters at most) and try again.

- [ ] **Step 3: Replying clears it**

```bash
cd /private/tmp/todo-note-trial/project && claude -p "Looks good, thanks." --resume SESSION_ID --settings ../claude-settings.json --strict-mcp-config --mcp-config ../claude-mcp.json --allowedTools mcp__todo-note
```

Run the `sqlite3` command again. Expected: the item's state is `cleared`.

- [ ] **Step 4: Codex does the same**

Follow the rule from Task 1, Step 4 about `--dangerously-bypass-hook-trust`.

```bash
cd /private/tmp/todo-note-trial/project && T=/private/tmp/todo-note-trial && H="[{hooks=[{type=\"command\",command=\"/usr/bin/env TODO_NOTE_HOME=$T/home $T/todo-note hook codex\"}]}]" && codex exec --skip-git-repo-check -s workspace-write --dangerously-bypass-hook-trust -c "mcp_servers.todo-note.command=\"$T/todo-note\"" -c 'mcp_servers.todo-note.args=["mcp","codex"]' -c "mcp_servers.todo-note.env={TODO_NOTE_HOME=\"$T/home\"}" -c "hooks.UserPromptSubmit=$H" -c "hooks.PostToolUse=$H" -c "hooks.Stop=$H" "Write a two-line goodbye message to goodbye.txt. I will need to check the wording before we use it."
```

Expected: one open `codex|review` item with a chat ID.

- [ ] **Step 5: Check the log**

```bash
cat /private/tmp/todo-note-trial/home/helper.log
```

Expected: no such file, or no errors.

- [ ] **Step 6: Record the results and commit**

Add a "Trial with the real helper" section to the results file: what each agent added, whether the chat matched, and any change to the instructions.

```bash
rm -r /private/tmp/todo-note-trial && cd "/path/to/Sticky-Notes-MCP" && git add docs Sources Tests && git commit -m "docs: record the trial with real agents" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

## What the spec covers, and where

| Spec section | Task |
|---|---|
| Data, items, chats, and rules | 2 |
| MCP tools | 5 |
| Hooks | 4 and 5 |
| Matching an item to its chat | 2 and 4, confirmed in 1 and 6 |
| Chat names | 3 and 4 |
| Privacy, safety, and database errors in the helper | 2, 4, and 5 |
| Test before building | 1 |
| The note, Approve, Connecting agents, and a damaged database | Part 2 |
