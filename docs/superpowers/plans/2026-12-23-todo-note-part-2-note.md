# Todo Note Part 2: The Note Implementation Plan

> Written when the app was still called Todo Note. It is now Sticky Notes MCP.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A yellow sticky note on the Mac's screen that shows what the agents are waiting for, opens their chats, approves items, and can tell an agent to go ahead.

**Architecture:** A SwiftUI view in an AppKit panel reads the database from part 1 once a second. `NoteModel` holds what the note shows and what each click does, and is tested without a window. Agents are continued and connected by running their own commands, never through a shell. A script puts the app and the helper in one bundle.

**Tech Stack:** Swift 6.4, Swift Package Manager, Swift Testing, AppKit, SwiftUI, ServiceManagement, and JavaScriptCore, which are all part of macOS. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-23-todo-note-design.md`, with `docs/superpowers/specs/2026-12-23-experiment-results.md`

All code below was compiled and tested in a throwaway copy while this plan was written, task by task.

## Global Constraints

- Targets macOS 26 or later. Personal use on one Mac. No third-party packages.
- No network requests from the app or helper.
- Data: `~/Library/Application Support/TodoNote/items.sqlite`.
- Text from agents is untrusted: always `Text(verbatim:)`, never a format string or Markdown.
- Commands run with separate arguments, never through a shell string. The one script, "Open in terminal", quotes its paths with `shellQuoted`.
- The app never passes a flag that skips an agent's permissions.
- Only `codex://threads/` addresses built by the app, `https` links, and file paths can be opened. Files are shown in Finder, not opened.
- Colors: body `#FEF49C`, top bar `#F7E15A`, border `#C9B53A`, text `#412402`. Geneva 13. 240 points wide. The same in light and dark mode.
- Undo lasts 5 seconds. A continued run is stopped after 30 minutes. Six items show until the note is expanded.
- Tests use temporary folders and stand-in commands. They never touch the real note, the user's agent settings, or a real agent.
- Only the user connects agents to the real note, by clicking Connect. No task edits `~/.claude`, `~/.claude.json`, or `~/.codex`.
- End every commit message with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Running commands on this Mac

- The project path contains a space, so quote it: `cd "/path/to/Sticky-Notes-MCP"`.
- Claude Code's sandbox blocks writing to `.git` and Swift's build files here. `git` and `swift` commands need to run outside it, which asks for permission as usual.
- Build once with `swift build --build-tests --disable-sandbox`, then run test groups at the same time with `swift test --skip-build --disable-sandbox --filter <name>`.
- Do not use `open` or `osascript` to start or steer apps. Ask the user to open the app, or start the program inside the bundle directly with `TODO_NOTE_HOME` set, which gives it its own note and settings.
- Work on the branch `part-2-note`.

## Files

| File | Responsibility |
|---|---|
| `Sources/TodoCore/Runs.swift` | What a continued run does to the note |
| `Sources/TodoCore/Repair.swift` | Replacing a damaged file |
| `Sources/TodoNote/Command.swift` | Running a program, with a time limit, and stopping it |
| `Sources/TodoNote/Agents.swift` | Finding `claude` and `codex`, and the command that continues a chat |
| `Sources/TodoNote/Settings.swift` | The user's choices |
| `Sources/TodoNote/Opening.swift` | Opening chats, links, and Terminal |
| `Sources/TodoNote/NoteModel.swift` | What the note shows and what each click does |
| `Sources/TodoNote/Style.swift` | Colors, font, buttons, and the words on each row |
| `Sources/TodoNote/NoteView.swift` | The note and its rows |
| `Sources/TodoNote/DetailView.swift` | The mini dialog |
| `Sources/TodoNote/AgentSettings.swift` | Editing an agent's settings text |
| `Sources/TodoNote/Connector.swift` | Connecting and disconnecting one agent |
| `Sources/TodoNote/ConnectView.swift` | The Connect agents window |
| `Sources/TodoNote/NoteWindow.swift` | The panel, its three places, and the menu bar icon |
| `Sources/TodoNote/NoteMenu.swift` | The right-click menu |
| `Sources/TodoNote/AppDelegate.swift`, `main.swift` | Starting, the timer, and quitting |
| `scripts/build-app.sh` | Building and installing `TodoNote.app` |
| `Tests/AppTests/` | Tests for the app, one file per unit |

---

### Task 1: Two checks with the user

These decide two small things. **No other task waits for them**, so start Task 2 right away. Their results are needed in Task 8.

**Files:**
- Modify: `docs/superpowers/specs/2026-12-23-experiment-results.md` (rows 2 and 4)

**Interfaces:**
- Produces: whether `Item.chatLink` stays (experiment 2), and whether the menu keeps "Continue after approve" (experiment 4)

- [ ] **Step 1: The Codex link**

Ask the user to run this and to say whether a chat opens that starts with "Call the add_item tool once":

```bash
open "codex://threads/01a2a23c-8c13-7952-9ab7-48854f58e0d0"
```

If it opens ChatGPT but not that chat, make `chatLink` in `Opening.swift` return nil for every item in Task 8, delete the test `aCodexItemOpensItsChat`, and change the spec's Actions table to "Opens the Codex app".

- [ ] **Step 2: Continuing an open chat**

Ask the user to start a Code chat in the Claude app in the Todo MCP folder, send "Remember the word blue. Reply with ok.", leave it open, and say so. Find its ID, which is the name of the newest file that contains the message:

```bash
grep -l "Remember the word blue" ~/.claude/projects/-Users-ted-Todo-MCP/*.jsonl | xargs ls -t | head -3
```

This session's own file also contains the words, so leave that one out. Then continue the chat in the background:

```bash
cd "/path/to/Sticky-Notes-MCP" && claude -p --resume CHAT_ID "Which word did I ask you to remember? Reply with that word only."
```

Expected: `blue`. Then ask the user to send "And what did you just tell me?" in the open chat.

| What happens in the open chat | Result |
|---|---|
| It knows about the background message, whether or not that is visible without reopening the chat | Works. Keep the menu entry. Note in "Known limits" if the chat has to be reopened to see it. |
| It answers, but the background message is lost, or there is an error | Leave it out: delete the "Continue after approve" line from `NoteMenu.make()` in Task 8, and mark the section "Toggle on" in the spec as version two. |

- [ ] **Step 3: Record the results and commit**

Fill in rows 2 and 4 of the first table in the results file.

```bash
git add docs/superpowers/specs/2026-12-23-experiment-results.md && git commit -m "docs: record the last two experiments" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 2: Safe changes in the engine

The app needs to change an item only if it is still what the user saw, to finish a run in one step, and to replace a damaged file.

**Files:**
- Create: `Sources/TodoCore/Runs.swift`, `Sources/TodoCore/Repair.swift`
- Modify: `Sources/TodoCore/Store.swift`, `Sources/TodoCore/HookHandler.swift`, `Sources/TodoCore/Item.swift`, `Sources/TodoCore/Database.swift`
- Test: `Tests/TodoCoreTests/RunTests.swift`, `Tests/TodoCoreTests/RepairTests.swift`
- Modify: `Tests/TodoCoreTests/StoreTests.swift`, `HookTests.swift`, `RecordedEventTests.swift`, and `Tests/HelperTests/MCPServerTests.swift` (they use `setState`, which goes away)

**Interfaces:**
- Consumes: part 1's `Store`, `Item`, `Draft`, `Chat`, and in tests `Note`, `chatA`, `chatB`
- Produces:
  - `Store.move(_ itemID: String, from: ItemState, to: ItemState, marker: String? = nil) throws -> Bool` replaces `setState`
  - `Store.startRun(_ itemID: String) throws -> Bool` (added in review: at most one run per chat)
  - `Store.finishRun(_ itemID: String, reply: String) throws`
  - `Store.failRun(_ itemID: String, marker: String) throws`
  - `Store.failAllRuns(marker: String) throws`
  - `Store.openReplacingDamaged(folder: URL, now: @escaping () -> Date = Date.init) throws -> (store: Store, wasDamaged: Bool)`
  - `Item.chat: Chat?`

- [ ] **Step 1: Write the failing tests**

Create `Tests/TodoCoreTests/RunTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoCore

/// Continuing an agent after the user approves its question.
struct RunTests {
    private func continuing(_ note: Note) throws -> String {
        try note.addFromTool(.question, "Send it?", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        #expect(try note.store.move(id, from: .open, to: .continuing))
        return id
    }

    @Test func anItemThatChangedInTheMeantimeIsNotMoved() throws {
        let note = try Note()
        try note.addFromTool(.question, "Send it?", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        try note.hook("UserPromptSubmit", ["prompt": "No, wait"])
        #expect(try !note.store.move(id, from: .open, to: .continuing))
        #expect(try note.store.items(folder: chatA.folder).map(\.state) == [.cleared])
    }

    @Test func aFinishedRunLeavesTheReplyToReview() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.store.finishRun(id, reply: "\nSent the proposal.\nIt went to Acme.")
        let item = try #require(try note.store.visibleItems().first)
        #expect(item.kind == .review)
        #expect(item.title == "Sent the proposal.")
        #expect(item.details == "\nSent the proposal.\nIt went to Acme.")
        #expect(item.chatID == chatA.id)
        #expect(try note.store.items(folder: chatA.folder, state: .approved).map(\.id) == [id])
    }

    @Test func aFinishedRunAddsNothingWhenTheAgentAddedItsOwnItem() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.addFromTool(.review, "Check the sent mail", to: chatA)
        try note.store.finishRun(id, reply: "Sent.")
        #expect(try note.titles() == ["Check the sent mail"])
    }

    @Test func aFailedRunBringsTheQuestionBack() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.store.failRun(id, marker: "Couldn't continue")
        let item = try #require(try note.store.visibleItems().first)
        #expect(item.id == id)
        #expect(item.state == .open)
        #expect(item.marker == "Couldn't continue")
    }

    @Test func aFailedRunDoesNotReplaceANewerItem() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.addFromTool(.question, "Which address?", to: chatA)
        try note.store.failRun(id, marker: "Couldn't continue")
        #expect(try note.titles() == ["Which address?"])
    }

    @Test func runsCutOffByACrashComeBack() throws {
        let note = try Note()
        _ = try continuing(note)
        try note.addFromTool(.review, "Other chat", to: chatB)
        try note.store.failAllRuns(marker: "Couldn't confirm it finished")
        #expect(try note.store.visibleItems().map(\.marker) == ["Couldn't confirm it finished", nil])
    }

    @Test func approvingBeforeTheChatIsKnownDoesNotClearTheChatsItem() throws {
        let note = try Note()
        try note.addFromTool(.review, "Current", to: chatA)
        let id = try note.store.add(Draft(kind: .review, title: "Quick"), agent: .claude, folder: chatA.folder)
        try note.store.move(id, from: .open, to: .approved)
        try note.store.attach(itemID: id, to: chatA)
        #expect(try note.titles() == ["Current"])
    }

    @Test func aReviewApprovedDuringALongTurnIsNotAddedAgain() throws {
        let note = try Note()
        try note.hook("UserPromptSubmit", ["prompt": "Go"])
        note.wait(60)
        try note.addFromTool(.review, "Check the page", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        try note.store.move(id, from: .open, to: .approved)
        note.wait(600)
        try note.hook("Stop", ["last_assistant_message": "All done."])
        #expect(try note.titles().isEmpty)

        try note.hook("UserPromptSubmit", ["prompt": "Another one"])
        note.wait(600)
        try note.hook("Stop", ["last_assistant_message": "Also done."])
        #expect(try note.titles() == ["Also done."])
    }
}
```

Create `Tests/TodoCoreTests/RepairTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoCore

struct RepairTests {
    private func files(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func aHealthyNoteIsLeftAlone() throws {
        let note = try Note()
        try note.addFromTool(.todo, "Keep me", to: chatA)
        let (store, wasDamaged) = try Store.openReplacingDamaged(folder: note.folder)
        #expect(!wasDamaged)
        #expect(try store.visibleItems().map(\.title) == ["Keep me"])
    }

    @Test func aDamagedNoteIsSetAsideAndReplaced() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("this is not a database, but it is long enough to look like one".utf8)
            .write(to: folder.appending(path: "items.sqlite"))

        let (store, wasDamaged) = try Store.openReplacingDamaged(
            folder: folder, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        #expect(wasDamaged)
        #expect(try store.visibleItems().isEmpty)
        let set = try files(in: folder).filter { $0.contains("damaged") && $0.hasSuffix(".sqlite") }
        #expect(set == ["items-damaged-2027-01-15T080000Z.sqlite"])
        #expect(try String(contentsOf: folder.appending(path: set[0]), encoding: .utf8).hasPrefix("this is not"))
    }

    @Test func aNoteDamagedInTheMiddleIsNoticed() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let store = try Store(folder: folder)
            for number in 1...200 {
                _ = try store.add(Draft(kind: .todo, title: "Item \(number)", details: String(repeating: "x", count: 500)),
                                  agent: .claude, folder: "/work")
            }
        }
        let path = folder.appending(path: "items.sqlite")
        var bytes = try Data(contentsOf: path)
        #expect(bytes.count > 40_960)
        bytes.replaceSubrange(20_480..<36_864, with: Data(repeating: 0xA5, count: 16_384))
        try bytes.write(to: path)
        #expect(try Store.openReplacingDamaged(folder: folder).wasDamaged)
    }
}
```

Update the existing tests with this patch (save it and use `git apply`):

```diff
--- a/Tests/TodoCoreTests/StoreTests.swift
+++ b/Tests/TodoCoreTests/StoreTests.swift
@@ -74,7 +74,7 @@
     @Test func approvedItemsLeaveTheNoteAndAreDeletedAfter30Days() throws {
         let note = try Note()
         let id = try note.store.add(Draft(kind: .todo, title: "Old"), agent: .claude, folder: "/work")
-        try note.store.setState(.approved, itemID: id)
+        try note.store.move(id, from: .open, to: .approved)
         #expect(try note.titles().isEmpty)
         #expect(try note.store.items(folder: "/work", state: .approved).count == 1)
 
@@ -89,8 +89,8 @@
     @Test func reopeningAnItemPutsItBack() throws {
         let note = try Note()
         let id = try note.store.add(Draft(kind: .todo, title: "Undo me"), agent: .claude, folder: "/work")
-        try note.store.setState(.approved, itemID: id)
-        try note.store.setState(.open, itemID: id, marker: "Couldn't continue")
+        try note.store.move(id, from: .open, to: .approved)
+        try note.store.move(id, from: .approved, to: .open, marker: "Couldn't continue")
         #expect(try note.store.visibleItems().first?.marker == "Couldn't continue")
     }
 }
--- a/Tests/TodoCoreTests/HookTests.swift
+++ b/Tests/TodoCoreTests/HookTests.swift
@@ -95,7 +95,7 @@
         let note = try Note()
         try note.addFromTool(.question, "Send it?", to: chatA)
         let id = try #require(try note.store.visibleItems().first?.id)
-        try note.store.setState(.continuing, itemID: id)
+        try note.store.move(id, from: .open, to: .continuing)
         try note.hook("UserPromptSubmit", ["prompt": "Approved"])
         note.wait(600)
         try note.hook("Stop", ["last_assistant_message": "Sent."])
--- a/Tests/TodoCoreTests/RecordedEventTests.swift
+++ b/Tests/TodoCoreTests/RecordedEventTests.swift
@@ -168,7 +168,7 @@
     @Test func anItemAddedWhileContinuingIsAttachedAndNothingElseChanges() throws {
         try note.addFromTool(.question, "Send it?", to: chat)
         let continuing = try #require(try note.store.visibleItems().first?.id)
-        try note.store.setState(.continuing, itemID: continuing)
+        try note.store.move(continuing, from: .open, to: .continuing)
         let added = try note.store.add(Draft(kind: .review, title: "Probe"), agent: .claude, folder: "/elsewhere")
 
         try send("claude/item-added", ["tool_response": [["type": "text", "text": HookHandler.receipt(for: added)]]])
--- a/Tests/HelperTests/MCPServerTests.swift
+++ b/Tests/HelperTests/MCPServerTests.swift
@@ -52,7 +52,7 @@
         #expect(added.text == HookHandler.receipt(for: item.id))
         #expect(item.question == "Send it to Acme?")
 
-        try store.setState(.approved, itemID: item.id)
+        try store.move(item.id, from: .open, to: .approved)
         #expect(try call("list_items", ["folder": "/work", "state": "approved"]).text.contains("Send proposal"))
         #expect(try call("list_items", ["folder": "/other"]).text == "[]")
     }
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift build --build-tests --disable-sandbox`
Expected: errors such as "type 'Store' has no member 'openReplacingDamaged'".

- [ ] **Step 3: Change the engine**

Apply this patch:

```diff
--- a/Sources/TodoCore/Database.swift
+++ b/Sources/TodoCore/Database.swift
@@ -5,6 +5,9 @@
     public let code: Int32
     public let message: String
     public var description: String { "SQLite error \(code): \(message)" }
+
+    /// The file itself is broken, so trying again will not help.
+    public var isDamage: Bool { [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xFF) }
 }
 
 enum Value: Equatable {
--- a/Sources/TodoCore/HookHandler.swift
+++ b/Sources/TodoCore/HookHandler.swift
@@ -93,12 +93,11 @@
 
     private func finishTurn(_ event: [String: Any], chat: Chat) throws {
         try store.clearPermissions(.all, chat: chat)
-        let length = try store.endTurn(chat: chat) ?? 0
-        let hasItem = try store.hasItem(chat: chat, kinds: [.question, .review], state: .open)
-        guard length >= Store.longTurn, !hasItem else { return }
-        let message = event["last_assistant_message"] as? String ?? ""
-        let firstLine = message.split(whereSeparator: \.isNewline).map(String.init).first(where: \.isVisible)
-        try store.add(Draft(kind: .review, title: firstLine ?? "Finished working", details: message), chat: chat)
+        guard let length = try store.endTurn(chat: chat), length >= Store.longTurn,
+              try !store.hasItem(chat: chat, kinds: [.question, .review], state: .open),
+              // One the user has approved already must not come back as a second review.
+              try !store.hasStatusItem(chat: chat, since: store.timestamp - length) else { return }
+        try store.add(.review(of: event["last_assistant_message"] as? String ?? ""), chat: chat)
     }
 
     private func request(for tool: String, _ event: [String: Any]) -> Draft {
--- a/Sources/TodoCore/Item.swift
+++ b/Sources/TodoCore/Item.swift
@@ -40,6 +40,12 @@
         self.prompt = prompt?.cleaned(to: 8_000)
         self.link = link?.safeLink
     }
+
+    /// A review of an agent's last message, titled with its first line that has text.
+    static func review(of message: String) -> Draft {
+        let firstLine = message.split(whereSeparator: \.isNewline).map(String.init).first(where: \.isVisible)
+        return Draft(kind: .review, title: firstLine ?? "Finished working", details: message)
+    }
 }
 
 public struct Item: Equatable, Sendable {
@@ -59,4 +65,7 @@
     public let marker: String?
     public let createdAt: Date
     public let toolName: String?
+
+    /// Nil while the chat is unknown.
+    public var chat: Chat? { chatID.flatMap { Chat(agent: agent, id: $0, folder: folder) } }
 }
--- a/Sources/TodoCore/Store.swift
+++ b/Sources/TodoCore/Store.swift
@@ -69,13 +69,15 @@
     public func attach(itemID: String, to chat: Chat) throws {
         try transaction {
             let match = try db.run(
-                "SELECT kind, title FROM items WHERE id = ? AND agent = ? AND chat_id IS NULL",
+                "SELECT kind, title, state FROM items WHERE id = ? AND agent = ? AND chat_id IS NULL",
                 [.text(itemID), .text(chat.agent.rawValue)]).first
             guard let match, let kind = match["kind"]?.string.flatMap(Kind.init),
                   let title = match["title"]?.string else { return }
 
             var createdAt: Double?
-            if kind == .todo {
+            if match["state"]?.string != ItemState.open.rawValue {
+                // Already closed by the user, so it takes nothing else's place.
+            } else if kind == .todo {
                 createdAt = try db.run("""
                     SELECT created_at FROM items WHERE agent = ? AND chat_id = ? AND kind = 'todo'
                       AND state = 'open' AND title = ? COLLATE NOCASE
@@ -97,11 +99,16 @@
 
     // MARK: Changing
 
-    public func setState(_ state: ItemState, itemID: String, marker: String? = nil) throws {
+    /// Moves an item from one state to another, and says whether it did.
+    /// It does nothing if the item is no longer in `from`, for example because the user has replied in the chat.
+    @discardableResult
+    public func move(_ itemID: String, from: ItemState, to state: ItemState, marker: String? = nil) throws -> Bool {
         let isClosed = state == .approved || state == .cleared
-        try db.run("UPDATE items SET state = ?, marker = ?, updated_at = ?, closed_at = ? WHERE id = ?",
-                   [.text(state.rawValue), Value(marker), .real(timestamp),
-                    isClosed ? .real(timestamp) : .null, .text(itemID)])
+        return try !db.run("""
+            UPDATE items SET state = ?, marker = ?, updated_at = ?, closed_at = ? WHERE id = ? AND state = ?
+            RETURNING id
+            """, [.text(state.rawValue), Value(marker), .real(timestamp),
+                  isClosed ? .real(timestamp) : .null, .text(itemID), .text(from.rawValue)]).isEmpty
     }
 
     /// Clears the chat's open items of these kinds. To-dos are only ever closed by the user.
@@ -144,12 +151,20 @@
                           [.text(folder.folderPath)] + (state.map { [.text($0.rawValue)] } ?? []))
     }
 
-    public func hasItem(chat: Chat, kinds: [Kind], state: ItemState) throws -> Bool {
+    func hasItem(chat: Chat, kinds: [Kind], state: ItemState) throws -> Bool {
         try select("WHERE items.agent = ? AND items.chat_id = ? AND items.state = ?",
                    [.text(chat.agent.rawValue), .text(chat.id), .text(state.rawValue)])
             .contains { kinds.contains($0.kind) }
     }
 
+    /// Whether the chat got a question or review since `date`, even one that is closed by now.
+    func hasStatusItem(chat: Chat, since date: Double) throws -> Bool {
+        try !db.run("""
+            SELECT 1 FROM items WHERE agent = ? AND chat_id = ? AND kind IN ('question', 'review') AND created_at >= ?
+            LIMIT 1
+            """, [.text(chat.agent.rawValue), .text(chat.id), .real(date)]).isEmpty
+    }
+
     // MARK: Helpers
 
     var timestamp: Double { now().timeIntervalSince1970 }
@@ -193,7 +208,7 @@
         return id
     }
 
-    private func select(_ rest: String, _ values: [Value] = []) throws -> [Item] {
+    func select(_ rest: String, _ values: [Value] = []) throws -> [Item] {
         try db.run("""
             SELECT items.*, chats.chat_name FROM items
             LEFT JOIN chats ON chats.agent = items.agent AND chats.chat_id = items.chat_id \(rest)
```

Create `Sources/TodoCore/Runs.swift`:

```swift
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
```

Create `Sources/TodoCore/Repair.swift`:

```swift
import Foundation

extension Store {
    /// Opens the note. A damaged file is set aside under another name and a new one is started.
    public static func openReplacingDamaged(
        folder: URL, now: @escaping () -> Date = Date.init
    ) throws -> (store: Store, wasDamaged: Bool) {
        do {
            let store = try Store(folder: folder, now: now)
            try store.checkFile()
            return (store, false)
        } catch let error as DatabaseError where error.isDamage {
            let stamp = now().formatted(.iso8601.timeSeparator(.omitted).dateTimeSeparator(.standard))
            for ending in ["", "-wal", "-shm"] {
                let file = folder.appending(path: "items.sqlite\(ending)")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                try FileManager.default.moveItem(
                    at: file, to: folder.appending(path: "items-damaged-\(stamp).sqlite\(ending)"))
            }
            return (try Store(folder: folder, now: now), true)
        }
    }

    private func checkFile() throws {
        let result = try db.run("PRAGMA quick_check(1)").first?["quick_check"]?.string ?? "no answer"
        guard result == "ok" else { throw DatabaseError(code: 11, message: result) }
    }
}
```

- [ ] **Step 4: Run all tests**

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox`
Expected: `90 tests in 8 suites passed` and `19 tests in 2 suites passed`, without warnings.

- [ ] **Step 5: Commit**

```bash
git add Sources/TodoCore Tests/TodoCoreTests Tests/HelperTests && git commit -m "feat: change items only from the state the user saw, and repair a damaged note" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 3: Running the agents' commands

**Files:**
- Modify: `Package.swift`
- Create: `Sources/TodoNote/Command.swift`, `Sources/TodoNote/Agents.swift`, `Sources/TodoNote/main.swift`
- Test: `Tests/AppTests/CommandTests.swift`

**Interfaces:**
- Consumes: `Agent`, `Item`, `Item.chat`
- Produces:
  - `Command(executable: URL, arguments: [String], folder: URL? = nil, searchPath: String, environment: [String: String] = [:])` with `run(limit: TimeInterval) async throws -> String`, and `Command.Failure(description:)`
  - `Agent.name`, `Agent.appID`, `Agent.executable(in searchPath: String) -> URL?`, `Agent.continuing(_ item: Item, searchPath: String) throws -> Command`
  - `LoginShell.searchPath() async throws -> String`, `LoginShell.path(in: String) throws -> String`
  - `shellQuoted(_ text: String) -> String`

- [ ] **Step 1: Add the targets**

```diff
--- a/Package.swift
+++ b/Package.swift
@@ -7,11 +7,14 @@
     products: [
         .library(name: "TodoCore", targets: ["TodoCore"]),
         .executable(name: "todo-note", targets: ["todo-note"]),
+        .executable(name: "TodoNote", targets: ["TodoNote"]),
     ],
     targets: [
         .target(name: "TodoCore"),
         .executableTarget(name: "todo-note", dependencies: ["TodoCore"]),
+        .executableTarget(name: "TodoNote", dependencies: ["TodoCore"]),
         .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
         .testTarget(name: "HelperTests", dependencies: ["todo-note", "TodoCore"]),
+        .testTarget(name: "AppTests", dependencies: ["TodoNote", "TodoCore"]),
     ]
 )
```

Create `Sources/TodoNote/main.swift`. Task 7 replaces it:

```swift
import AppKit
```

- [ ] **Step 2: Write the failing tests**

Create `Tests/AppTests/CommandTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

struct CommandTests {
    private func shell(_ script: String) -> Command {
        Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", script], folder: URL(filePath: "/private/tmp"),
                searchPath: "/usr/bin:/bin", environment: ["EXTRA": "yes"])
    }

    @Test func returnsWhatTheProgramPrinted() async throws {
        #expect(try await shell("pwd; echo $PATH $EXTRA; echo hidden >&2").run(limit: 10) == "/private/tmp\n/usr/bin:/bin yes\n")
    }

    @Test func throwsWhenTheProgramFailsOrIsMissing() async {
        await #expect(throws: Command.Failure.self) { try await shell("echo half; exit 3").run(limit: 10) }
        let missing = Command(executable: URL(filePath: "/nowhere/claude"), arguments: [], searchPath: "")
        await #expect(throws: (any Error).self) { try await missing.run(limit: 10) }
    }

    @Test func stopsAtTheLimitEvenIfTheProgramRefuses() async {
        let start = Date()
        await #expect(throws: Command.Failure.self) { try await shell("trap '' TERM; sleep 60").run(limit: 0.2) }
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func doesNotWaitForWhatTheProgramLeavesRunning() async throws {
        let start = Date()
        #expect(try await shell("sleep 5 & echo done").run(limit: 30) == "done\n")
        #expect(Date().timeIntervalSince(start) < 4)
    }

    @Test func findsTheLoginShellsPathAmongOtherOutput() throws {
        #expect(try LoginShell.path(in: "Welcome!\n@path=/a:/b c\nbye") == "/a:/b c")
        #expect(throws: Command.Failure.self) { try LoginShell.path(in: "Welcome!") }
    }

    @Test func quotesTextForTheShell() async throws {
        let text = "it's $(whoami) `id` \"x\" \\ ; *"
        #expect(try await shell("printf %s \(shellQuoted(text))").run(limit: 10) == text)
    }
}
```

Run: `swift build --build-tests --disable-sandbox`
Expected: errors such as "cannot find type 'Command' in scope".

- [ ] **Step 3: Write the code**

Create `Sources/TodoNote/Command.swift`:

```swift
import Foundation
import Synchronization
import TodoCore

/// A program to run, with its arguments kept separate so that no shell reads them.
struct Command: Equatable, Sendable {
    struct Failure: Error, CustomStringConvertible { let description: String }

    var executable: URL
    var arguments: [String]
    var folder: URL?
    var searchPath: String
    var environment: [String: String] = [:]

    /// Runs the program and returns what it printed. Throws if it fails, takes longer than `limit`,
    /// or the task is cancelled. In the last two cases it is stopped first, with everything it started.
    func run(limit: TimeInterval) async throws -> String {
        // A file, not a pipe: something the program leaves running could keep a pipe open for ever.
        let output = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw Failure(description: "cannot write a temporary file") }
        defer { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment
            .merging(["PATH": searchPath]) { $1 }.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = FileHandle.nullDevice

        let wasStopped = Mutex(false)
        let stop: @Sendable () -> Void = {
            wasStopped.withLock { $0 = true }
            Self.stop(process)
        }
        let status = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Int32, any Error>) in
                process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    done.resume(throwing: error)
                    return
                }
                if Task.isCancelled { stop() }
                DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if process.isRunning { stop() } }
            }
        } onCancel: {
            stop()
        }
        if wasStopped.withLock({ $0 }) { throw Failure(description: "stopped") }
        guard status == 0 else { throw Failure(description: "exit code \(status)") }
        return String(decoding: try Data(contentsOf: output), as: UTF8.self)
    }

    /// Asks the program and its children to stop, and insists after 3 seconds.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        let id = process.processIdentifier
        signal(id, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { signal(id, SIGKILL) } }
    }

    private static func signal(_ id: pid_t, _ signal: Int32) {
        // Foundation starts each program in its own process group. Without one, only the program is signalled.
        if getpgid(id) == id { kill(-id, signal) } else { kill(id, signal) }
    }
}
```

Create `Sources/TodoNote/Agents.swift`:

```swift
import Foundation
import TodoCore

extension Agent {
    var name: String { self == .claude ? "Claude" : "Codex" }
    /// The Codex app is part of ChatGPT, and keeps its own identifier.
    var appID: String { self == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex" }

    /// Where the agent's command is, or nil if it is not in `searchPath`.
    func executable(in searchPath: String) -> URL? {
        searchPath.split(separator: ":").lazy
            .map { URL(filePath: String($0)).appending(path: rawValue) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Tells the agent to go ahead with a question the user approved. The user's own permission settings apply.
    func continuing(_ item: Item, searchPath: String) throws -> Command {
        guard let chat = item.chat, let question = item.question else {
            throw Command.Failure(description: "nothing to continue")
        }
        guard let executable = executable(in: searchPath) else {
            throw Command.Failure(description: "\(name) is not in the search path")
        }
        let message = "Approved by the user. Go ahead with: \"\(question)\""
        let arguments = self == .claude
            ? ["-p", "--resume", chat.id, message]
            : ["exec", "resume", chat.id, message]
        return Command(executable: executable, arguments: arguments, folder: URL(filePath: chat.folder),
                       searchPath: searchPath)
    }
}

enum LoginShell {
    /// Apps opened from the Finder get a bare `PATH`, so the user's own shell is asked for the real one.
    static func searchPath() async throws -> String {
        let shell = getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
        let command = Command(executable: URL(filePath: shell), arguments: ["-lic", "printf '\\n@path=%s\\n' \"$PATH\""],
                              searchPath: "/usr/bin:/bin:/usr/sbin:/sbin")
        return try path(in: await command.run(limit: 10))
    }

    /// Startup files can print things too, so the answer has a mark.
    static func path(in output: String) throws -> String {
        guard let line = output.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("@path=") }) else {
            throw Command.Failure(description: "the login shell did not answer")
        }
        return String(line.dropFirst("@path=".count))
    }
}

/// `'` cannot appear inside single quotes, so it is closed, escaped, and opened again.
func shellQuoted(_ text: String) -> String {
    "'" + text.replacing("'", with: "'\\''") + "'"
}
```

- [ ] **Step 4: Run the tests**

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter AppTests`
Expected: `6 tests in 1 suite passed`, without warnings.

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources/TodoNote Tests/AppTests && git commit -m "feat: run an agent's command with a time limit" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 4: What the note does

Everything behind the clicks, without a window.

**Files:**
- Create: `Sources/TodoNote/Settings.swift`, `Sources/TodoNote/Opening.swift`, `Sources/TodoNote/NoteModel.swift`
- Test: `Tests/AppTests/Support.swift`, `Tests/AppTests/NoteModelTests.swift` (also holds the opening tests), `Tests/AppTests/ContinueTests.swift`

**Interfaces:**
- Consumes: everything produced by Tasks 2 and 3
- Produces:
  - `Place` (`onTop`, `onDesktop`, `menuBar`) with `title`
  - `Settings(defaults: UserDefaults = .standard)` with `place`, `continuesAfterApprove`, `isRolledUp`, `corner: CGPoint?`, `searchPath: String`
  - `protocol Desktop` and `MacDesktop`; `Item.chatLink: URL?`; `Item.terminalScript(claude: URL) -> String?`
  - `NoteModel(folder:settings:desktop:now:)` with `items`, `shownItems`, `hiddenCount`, `waitingCount`, `approvals`, `notice`, `isExpanded`, `detailID`, `settings`, and `start()`, `refresh()`, `approve(_:)`, `undo(_:)`, `willContinue(_:)`, `dismiss(_:)`, `open(_:)`, `openChat(_:)`, `openInTerminal(_:)`, `openLink(_:)`, `report(_:)`, `dismissNotice()`, `quit() async`
  - In tests: `App`, `FakeDesktop`, `claudeChat`, `codexChat`

- [ ] **Step 1: Write the failing tests**

Create `Tests/AppTests/Support.swift`:

```swift
import Foundation
import TodoCore
@testable import TodoNote

let claudeChat = Chat(agent: .claude, id: "11111111-1111-4111-8111-111111111111", folder: "/private/tmp")!
let codexChat = Chat(agent: .codex, id: "22222222-2222-4222-8222-222222222222", folder: "/private/tmp")!

@MainActor
final class FakeDesktop: Desktop {
    var installed: Set<String> = [Agent.claude.appID, Agent.codex.appID]
    var events: [String] = []

    func isInstalled(_ appID: String) -> Bool { installed.contains(appID) }
    func openApp(_ appID: String) { events.append("app \(appID)") }
    func open(_ url: URL, with appID: String?) { events.append("open \(url.absoluteString) with \(appID ?? "default")") }
    func reveal(_ file: URL) { events.append("reveal \(file.path)") }
}

/// A note app in a temporary folder, with a clock the test controls and stand-ins for the agents' commands.
@MainActor
final class App {
    let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
    let desktop = FakeDesktop()
    let settings: Settings
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var model: NoteModel!
    private(set) var store: Store!
    private let defaultsName = "todo-note-tests-\(UUID().uuidString)"

    init() throws {
        settings = Settings(defaults: UserDefaults(suiteName: defaultsName)!)
        store = try Store(folder: folder, now: { [unowned self] in time })
        model = newModel()
        model.start()
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    func newModel() -> NoteModel {
        NoteModel(folder: folder, settings: settings, desktop: desktop, now: { [unowned self] in time })
    }

    func add(_ kind: Kind, _ title: String, question: String? = nil, link: String? = nil, chat: Chat? = claudeChat) throws -> Item {
        let id = try store.add(Draft(kind: kind, title: title, question: question, link: link),
                               agent: chat?.agent ?? .claude, folder: "/private/tmp")
        if let chat { try store.attach(itemID: id, to: chat) }
        model.refresh()
        return model.items.first { $0.id == id }!
    }

    func hook(_ name: String, _ fields: [String: Any] = [:], chat: Chat = claudeChat) throws {
        let event = fields.merging(["hook_event_name": name, "session_id": chat.id, "cwd": chat.folder]) { $1 }
        try HookHandler(store: store, agent: chat.agent).handle(JSONSerialization.data(withJSONObject: event))
    }

    func wait(_ seconds: TimeInterval) {
        time += seconds
        model.refresh()
    }

    func state(_ item: Item) throws -> ItemState? {
        try store.items(folder: item.folder).first { $0.id == item.id }?.state
    }

    /// Puts a script named `claude` or `codex` in the search path. `$ARGS` is a file for its arguments.
    func standIn(for agent: Agent, _ script: String) throws {
        let bin = folder.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let text = "#!/bin/sh\nARGS='\(folder.path)/args'\n\(script)\n"
        _ = FileManager.default.createFile(atPath: bin.appending(path: agent.rawValue).path, contents: Data(text.utf8),
                                           attributes: [.posixPermissions: 0o755])
        settings.searchPath = "\(bin.path):/usr/bin:/bin"
    }

    func text(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }

    /// Waits for real programs, so it uses the real clock.
    func until(_ condition: () throws -> Bool) async rethrows -> Bool {
        for _ in 0..<500 {
            if try condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}
```

Create `Tests/AppTests/NoteModelTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

@MainActor
struct NoteModelTests {
    @Test func showsSixItemsUntilExpanded() throws {
        let app = try App()
        for number in 1...8 { _ = try app.add(.todo, "Item \(number)") }
        #expect(app.model.shownItems.count == 6)
        #expect(app.model.hiddenCount == 2)
        app.model.isExpanded = true
        #expect(app.model.shownItems.count == 8)
        #expect(app.model.waitingCount == 8)
    }

    @Test func approvingIsSavedAfterFiveSeconds() throws {
        let app = try App()
        let item = try app.add(.review, "Check it")
        app.model.approve(item)
        app.wait(4)
        #expect(app.model.items == [item])
        #expect(app.model.waitingCount == 0)
        #expect(try app.state(item) == .open)
        app.wait(1)
        #expect(app.model.items.isEmpty)
        #expect(try app.state(item) == .approved)
    }

    @Test func undoKeepsTheItem() throws {
        let app = try App()
        let item = try app.add(.review, "Check it")
        app.model.approve(item)
        app.wait(4)
        app.model.undo(item)
        app.wait(10)
        #expect(app.model.items == [item])
        #expect(app.model.waitingCount == 1)
    }

    @Test func replyingInTheChatDuringTheUndoTimeWins() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        try app.standIn(for: .claude, #"echo ran > "$ARGS""#)
        let item = try app.add(.question, "Send it?", question: "Send it?")
        app.model.approve(item)
        app.wait(2)
        try app.hook("UserPromptSubmit", ["prompt": "No, wait"])
        app.wait(4)
        #expect(app.model.items.isEmpty)
        #expect(app.model.approvals.isEmpty)
        #expect(try app.state(item) == .cleared)
        #expect(app.text("args") == nil)
    }

    @Test func permissionRequestsCannotBeApprovedButCanBeDismissed() throws {
        let app = try App()
        try app.hook("PermissionRequest", ["tool_name": "Bash"], chat: codexChat)
        #expect(app.model.items.isEmpty)
        app.wait(10)
        let item = try #require(app.model.items.first)
        app.model.approve(item)
        #expect(app.model.approvals.isEmpty)
        app.model.dismiss(item)
        #expect(app.model.items.isEmpty)
    }

    @Test func aTickWithoutChangesLeavesTheListAlone() throws {
        let app = try App()
        _ = try app.add(.review, "Check it")
        nonisolated(unsafe) var changes = 0
        withObservationTracking { _ = app.model.items; _ = app.model.approvals } onChange: { changes += 1 }
        app.wait(1)
        #expect(changes == 0)
    }

    @Test func itemsLeftWorkingByACrashComeBack() throws {
        let app = try App()
        let item = try app.add(.question, "Send it?", question: "Send it?")
        try app.store.move(item.id, from: .open, to: .continuing)
        let next = app.newModel()
        next.start()
        #expect(next.items.map(\.state) == [.open])
        #expect(next.items.first?.marker == "Couldn't confirm it finished")
    }

    @Test func aDamagedNoteIsReplacedWhileTheAppRuns() throws {
        let app = try App()
        _ = try app.add(.review, "Lost")
        let file = app.folder.appending(path: "items.sqlite")
        for ending in ["-wal", "-shm"] { try? FileManager.default.removeItem(at: URL(filePath: file.path + ending)) }
        try Data(repeating: 0x5A, count: 8_192).write(to: file)
        let next = app.newModel()
        next.start()
        #expect(next.items.isEmpty)
        #expect(next.notice?.contains("damaged") == true)
        next.dismissNotice()
        next.refresh()
        #expect(next.notice == nil)
    }
}

/// What opens when the user clicks.
@MainActor
struct OpeningTests {
    @Test func aCodexItemOpensItsChat() throws {
        let app = try App()
        app.model.open(try app.add(.review, "Check it", chat: codexChat))
        #expect(app.desktop.events == ["open codex://threads/\(codexChat.id) with com.openai.codex"])
    }

    @Test func otherItemsOpenTheirApp() throws {
        let app = try App()
        app.model.open(try app.add(.review, "Claude's"))
        let unknown = try app.store.add(Draft(kind: .review, title: "No chat"), agent: .codex, folder: "/private/tmp")
        app.model.refresh()
        app.model.open(try #require(app.model.items.first { $0.id == unknown }))
        #expect(app.desktop.events == ["app com.anthropic.claudefordesktop", "app com.openai.codex"])
    }

    @Test func aToDoOpensItsDialog() throws {
        let app = try App()
        let item = try app.add(.todo, "Create proposal")
        app.model.open(item)
        #expect(app.model.detailID == item.id)
        #expect(app.desktop.events.isEmpty)
    }

    @Test func aMissingAppIsReported() throws {
        let app = try App()
        app.desktop.installed = []
        app.model.open(try app.add(.review, "Check it", chat: codexChat))
        #expect(app.model.notice == "Codex isn't installed.")
        #expect(app.desktop.events.isEmpty)
    }

    @Test func linksOpenAndFilesAreOnlyShown() throws {
        let app = try App()
        let file = app.folder.appending(path: "items.sqlite").path
        app.model.openLink(try app.add(.todo, "Web", link: "https://example.com/a?b=c"))
        app.model.openLink(try app.add(.todo, "File", link: file))
        #expect(app.desktop.events == ["open https://example.com/a?b=c with default", "reveal \(file)"])
        app.model.openLink(try app.add(.todo, "Gone", link: "/private/tmp/not-there-\(UUID().uuidString)"))
        #expect(app.model.notice == "That file isn't there anymore.")
        #expect(app.desktop.events.count == 2)
    }

    @Test func theTerminalScriptSurvivesAnAwkwardFolder() async throws {
        let app = try App()
        let odd = app.folder.appending(path: "it's $(touch pwned) \"odd\"")
        try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
        try app.standIn(for: .claude, #"pwd > "$ARGS"; echo "$@" >> "$ARGS""#)
        let chat = try #require(Chat(agent: .claude, id: claudeChat.id, folder: odd.path))
        app.model.openInTerminal(try app.add(.review, "Check it", chat: chat))

        let event = try #require(app.desktop.events.first)
        let script = try #require(URL(string: String(event.dropFirst("open ".count).dropLast(" with default".count))))
        #expect(script.pathExtension == "command")
        _ = try await Command(executable: script, arguments: [], searchPath: "/usr/bin:/bin").run(limit: 10)
        #expect(app.text("args")?.hasSuffix("/it's $(touch pwned) \"odd\"\n--resume \(claudeChat.id)\n") == true)
        #expect(!FileManager.default.fileExists(atPath: script.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: odd.path).isEmpty)
    }
}
```

Create `Tests/AppTests/ContinueTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

/// Continuing an agent after Approve, with scripts standing in for `claude` and `codex`.
@MainActor
struct ContinueTests {
    /// Approves a question and lets the undo time pass.
    private func approve(in app: App, chat: Chat = claudeChat) throws -> Item {
        app.settings.continuesAfterApprove = true
        let item = try app.add(.question, "Send it?", question: "Send \"it\" to $HOME?", chat: chat)
        app.model.approve(item)
        app.wait(5)
        #expect(app.model.items.first?.state == .continuing)
        return item
    }

    @Test(arguments: [(claudeChat, "-p\n--resume"), (codexChat, "exec\nresume")])
    func theReplyBecomesAReview(chat: Chat, start: String) async throws {
        let app = try App()
        try app.standIn(for: chat.agent, #"printf '%s\n' "$@" > "$ARGS"; echo "Sent it.""#)
        let item = try approve(in: app, chat: chat)
        #expect(await app.until { app.model.refresh(); return app.model.items.first?.kind == .review })
        #expect(app.model.items.map(\.title) == ["Sent it."])
        #expect(try app.state(item) == .approved)
        #expect(app.text("args") == """
            \(start)
            \(chat.id)
            Approved by the user. Go ahead with: "Send "it" to $HOME?"

            """)
        #expect(app.desktop.events.isEmpty)
    }

    @Test func aFailureBringsTheQuestionBackAndOpensTheChat() async throws {
        let app = try App()
        try app.standIn(for: .claude, "exit 3")
        let item = try approve(in: app)
        #expect(await app.until { app.model.refresh(); return app.model.items.first?.state == .open })
        #expect(app.model.items.first?.id == item.id)
        #expect(app.model.items.first?.marker == "Couldn't continue")
        #expect(app.desktop.events == ["app com.anthropic.claudefordesktop"])
    }

    @Test func aMissingCommandIsAFailureToo() async throws {
        let app = try App()
        app.settings.searchPath = "/usr/bin:/bin"
        _ = try approve(in: app)
        #expect(await app.until { app.model.refresh(); return app.model.items.first?.marker == "Couldn't continue" })
    }

    @Test func aSecondQuestionWaitsUntilTheChatIsFree() async throws {
        let app = try App()
        try app.standIn(for: .claude, #"echo start >> "$ARGS"; until [ -e "$ARGS.go" ]; do sleep 0.05; done; echo end >> "$ARGS""#)
        _ = try approve(in: app)
        #expect(await app.until { app.text("args") == "start\n" })

        let second = try app.add(.question, "And this?", question: "This too?")
        app.model.approve(second)
        app.wait(60)
        #expect(try app.state(second) == .open)
        #expect(app.model.approvals[second.id] != nil)

        _ = FileManager.default.createFile(atPath: app.folder.appending(path: "args.go").path, contents: nil)
        #expect(await app.until { app.model.refresh(); return app.text("args") == "start\nend\nstart\nend\n" })
        #expect(await app.until { app.model.refresh(); return app.model.items.first?.kind == .review })
        #expect(try app.state(second) == .approved)
        #expect(app.model.items.count == 1)
    }

    @Test func quittingStopsTheAgentAndItsChildren() async throws {
        let app = try App()
        try app.standIn(for: .claude, #"sleep 60 & echo $! > "$ARGS"; wait"#)
        _ = try approve(in: app)
        #expect(await app.until { app.text("args")?.hasSuffix("\n") == true })
        let child = try #require(app.text("args").flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) })
        await app.model.quit()
        #expect(await app.until { kill(child, 0) != 0 })
        #expect(try app.store.visibleItems().map(\.marker) == ["Couldn't confirm it finished"])
        #expect(app.desktop.events.isEmpty)
    }

    @Test func quittingDuringTheUndoTimeSendsNothing() async throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        try app.standIn(for: .claude, #"echo ran > "$ARGS""#)
        let question = try app.add(.question, "Send it?", question: "Send it?")
        let toDo = try app.add(.todo, "Done already")
        app.model.approve(question)
        app.model.approve(toDo)
        await app.model.quit()
        #expect(try app.state(question) == .open)
        #expect(try app.state(toDo) == .approved)
        #expect(app.text("args") == nil)
    }

    @Test func onlyQuestionsFromAKnownChatContinue() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        #expect(!app.model.willContinue(try app.add(.question, "No chat", question: "OK?", chat: nil)))
        #expect(!app.model.willContinue(try app.add(.todo, "To do")))
        let question = try app.add(.question, "Send it?", question: "OK?")
        #expect(app.model.willContinue(question))
        app.settings.continuesAfterApprove = false
        #expect(!app.model.willContinue(question))
    }
}
```

Run: `swift build --build-tests --disable-sandbox`
Expected: errors such as "cannot find 'NoteModel' in scope".

- [ ] **Step 2: Write the code**

Create `Sources/TodoNote/Settings.swift`:

```swift
import Foundation
import Observation

enum Place: String, CaseIterable {
    case onTop, onDesktop, menuBar

    var title: String {
        switch self {
        case .onTop: "Always on top"
        case .onDesktop: "On the desktop"
        case .menuBar: "Menu bar only"
        }
    }
}

/// The user's choices, remembered between launches.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let defaults: UserDefaults

    var place: Place { didSet { defaults.set(place.rawValue, forKey: "place") } }
    var continuesAfterApprove: Bool { didSet { defaults.set(continuesAfterApprove, forKey: "continuesAfterApprove") } }
    var isRolledUp: Bool { didSet { defaults.set(isRolledUp, forKey: "isRolledUp") } }
    /// The note's top left corner on the screen. Nil until the user has moved it.
    var corner: CGPoint? {
        didSet { defaults.set(corner.map { [$0.x, $0.y] }, forKey: "corner") }
    }
    /// The `PATH` of the user's login shell, where `claude` and `codex` are found.
    var searchPath: String { didSet { defaults.set(searchPath, forKey: "searchPath") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        place = defaults.string(forKey: "place").flatMap(Place.init) ?? .onTop
        continuesAfterApprove = defaults.bool(forKey: "continuesAfterApprove")
        isRolledUp = defaults.bool(forKey: "isRolledUp")
        let saved = defaults.array(forKey: "corner") as? [Double] ?? []
        corner = saved.count == 2 ? CGPoint(x: saved[0], y: saved[1]) : nil
        searchPath = defaults.string(forKey: "searchPath") ?? ""
    }
}
```

Create `Sources/TodoNote/Opening.swift`:

```swift
import AppKit
import TodoCore

/// The world outside the note. Tests use their own.
@MainActor
protocol Desktop {
    func isInstalled(_ appID: String) -> Bool
    func openApp(_ appID: String)
    func open(_ url: URL, with appID: String?)
    func reveal(_ file: URL)
}

struct MacDesktop: Desktop {
    func isInstalled(_ appID: String) -> Bool { location(appID) != nil }

    func openApp(_ appID: String) {
        guard let app = location(appID) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func open(_ url: URL, with appID: String?) {
        if let app = appID.flatMap(location) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func reveal(_ file: URL) { NSWorkspace.shared.activateFileViewerSelecting([file]) }

    private func location(_ appID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID)
    }
}

extension Item {
    /// Only Codex has a link to an exact chat.
    var chatLink: URL? {
        guard agent == .codex, let chat else { return nil }
        return URL(string: "codex://threads/\(chat.id)")
    }

    /// A script that continues the chat in Terminal. It deletes itself first.
    func terminalScript(claude: URL) -> String? {
        guard agent == .claude, let chat else { return nil }
        return """
            #!/bin/zsh
            rm -f -- "$0"
            cd -- \(shellQuoted(chat.folder)) && exec \(shellQuoted(claude.path)) --resume \(chat.id)

            """
    }
}
```

Create `Sources/TodoNote/NoteModel.swift`:

```swift
import AppKit
import Observation
import TodoCore

/// What the note shows, and what each click does.
@MainActor @Observable
final class NoteModel {
    static let undoTime: TimeInterval = 5
    static let runLimit: TimeInterval = 30 * 60
    static let shortList = 6

    struct Approval: Equatable {
        let date: Date
        /// The choice made when the user clicked, whatever the setting is by the time the undo has passed.
        let continuesAgent: Bool
    }

    private(set) var items: [Item] = []
    /// Crossed-off items that can still be undone. Nothing is saved until the time has passed.
    private(set) var approvals: [String: Approval] = [:]
    private(set) var notice: String?
    var isExpanded = false
    /// The item whose dialog is open.
    var detailID: String?

    let settings: Settings
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let desktop: any Desktop
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var store: Store?
    @ObservationIgnored private var runs: [String: Task<Void, Never>] = [:]

    init(folder: URL, settings: Settings, desktop: any Desktop = MacDesktop(), now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.settings = settings
        self.desktop = desktop
        self.now = now
    }

    var shownItems: ArraySlice<Item> { isExpanded ? items[...] : items.prefix(Self.shortList) }
    var hiddenCount: Int { items.count - shownItems.count }
    var waitingCount: Int { items.count { $0.state == .open && approvals[$0.id] == nil } }

    // MARK: Reading

    func start() {
        update { store in
            try store.failAllRuns(marker: "Couldn't confirm it finished")
            try store.deleteOldItems()
        }
        refresh()
    }

    /// Runs once a second. Reading a handful of rows costs less than working out whether they changed.
    func refresh() {
        for (id, approval) in approvals where now() >= approval.date + Self.undoTime { finish(id, approval) }
        update { store in
            let latest = try store.visibleItems()
            let open = Set(latest.filter { $0.state == .open }.map(\.id))
            // An item that was cleared or replaced in the meantime is no longer the one the user approved.
            if !approvals.keys.allSatisfy(open.contains) { approvals = approvals.filter { open.contains($0.key) } }
            if latest != items { items = latest }
            if let detailID, !latest.contains(where: { $0.id == detailID }) { self.detailID = nil }
        }
    }

    /// Every use of the database goes through here, so a damaged file is replaced wherever it is noticed.
    private func update(_ body: (Store) throws -> Void) {
        do {
            if store == nil {
                let opened = try Store.openReplacingDamaged(folder: folder, now: now)
                store = opened.store
                if opened.wasDamaged {
                    notice = "The note's file was damaged, so a new one was started. The old one is still in its folder."
                }
            }
            if let store { try body(store) }
            if notice == Self.unreadable { notice = nil }
        } catch {
            // Opened again next time. If the file is damaged, that replaces it.
            store = nil
            notice = notice ?? Self.unreadable
        }
    }

    private static let unreadable = "The note can't be read right now."

    func report(_ problem: String) { notice = problem }

    func dismissNotice() { notice = nil }

    // MARK: Approving

    func approve(_ item: Item) {
        guard item.kind != .permission, item.state == .open else { return }
        approvals[item.id] = Approval(date: now(), continuesAgent: willContinue(item))
        detailID = nil
    }

    func undo(_ item: Item) { approvals[item.id] = nil }

    func willContinue(_ item: Item) -> Bool {
        settings.continuesAfterApprove && item.kind == .question && item.question != nil && item.chat != nil
    }

    /// For a request whose chat is gone for good, so that nothing else would ever clear it.
    func dismiss(_ item: Item) {
        detailID = nil
        update { try $0.move(item.id, from: .open, to: .cleared) }
        refresh()
    }

    /// Tried again a second later if it doesn't work, for example because the chat is still busy with another
    /// question. If the user has answered in the chat since, `refresh` forgets the approval.
    private func finish(_ id: String, _ approval: Approval) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        update { store in
            guard try approval.continuesAgent ? store.startRun(id) : store.move(id, from: .open, to: .approved) else { return }
            approvals[id] = nil
            if approval.continuesAgent { runs[id] = Task { await continueAgent(item) } }
        }
    }

    private func continueAgent(_ item: Item) async {
        do {
            let command = try item.agent.continuing(item, searchPath: settings.searchPath)
            let reply = try await command.run(limit: Self.runLimit)
            update { try $0.finishRun(item.id, reply: reply) }
        } catch {
            let isQuitting = Task.isCancelled
            update {
                try $0.failRun(item.id, marker: isQuitting ? "Couldn't confirm it finished" : "Couldn't continue")
            }
            if !isQuitting { openChat(item) }
        }
        runs[item.id] = nil
    }

    /// Saves approvals that only close an item. Ones that would continue an agent stay open, and running agents stop.
    func quit() async {
        for (id, approval) in approvals where !approval.continuesAgent { finish(id, approval) }
        approvals = [:]
        let running = Array(runs.values)
        for run in running { run.cancel() }
        for run in running { await run.value }
    }

    // MARK: Opening

    func open(_ item: Item) {
        if item.kind == .todo { detailID = item.id } else { openChat(item) }
    }

    func openChat(_ item: Item) {
        guard desktop.isInstalled(item.agent.appID) else {
            notice = "\(item.agent.name) isn't installed."
            return
        }
        if let link = item.chatLink {
            desktop.open(link, with: item.agent.appID)
        } else {
            desktop.openApp(item.agent.appID)
        }
    }

    func openInTerminal(_ item: Item) {
        guard let claude = Agent.claude.executable(in: settings.searchPath),
              let script = item.terminalScript(claude: claude) else {
            notice = "The claude command wasn't found. Choose Connect agents… to look for it again."
            return
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "Claude \(UUID().uuidString.prefix(8)).command")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: 0o700]) else {
            notice = "Terminal couldn't be opened."
            return
        }
        desktop.open(file, with: nil)
    }

    func openLink(_ item: Item) {
        guard let link = item.link else { return }
        if !link.hasPrefix("/") {
            if let url = URL(string: link), url.scheme?.lowercased() == "https" { desktop.open(url, with: nil) }
        } else if FileManager.default.fileExists(atPath: link) {
            desktop.reveal(URL(filePath: link))
        } else {
            notice = "That file isn't there anymore."
        }
    }
}
```

- [ ] **Step 3: Run the tests**

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter AppTests`
Expected: `27 tests in 4 suites passed`, without warnings.

- [ ] **Step 4: Commit**

```bash
git add Sources/TodoNote Tests/AppTests && git commit -m "feat: approve, undo, open, and continue items" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 5: What the note looks like

**Files:**
- Create: `Sources/TodoNote/Style.swift`, `Sources/TodoNote/NoteView.swift`, `Sources/TodoNote/DetailView.swift`
- Test: `Tests/AppTests/RowTests.swift`

**Interfaces:**
- Consumes: `NoteModel`, `Settings`, and in tests `App`
- Produces: `NoteView(model: NoteModel, onResize: (CGSize) -> Void)`, `DetailView(model:item:)`, `Style.width`, `Item.status`, `Item.origin`, `Item.hasMore`

- [ ] **Step 1: Write the failing tests**

Create `Tests/AppTests/RowTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

/// The words on each row.
@MainActor
struct RowTests {
    @Test func eachKindSaysWhatItNeeds() throws {
        let app = try App()
        #expect(try app.add(.question, "Q", question: "OK?").status == "needs your yes")
        #expect(try app.add(.review, "R", chat: codexChat).status == "ready to review")
        #expect(try app.add(.todo, "T").status == "to do")
        for (tool, status) in [("Bash", "needs permission"), ("AskUserQuestion", "needs your answer")] {
            try app.hook("PermissionRequest", ["tool_name": tool])
            app.wait(6)
            try app.hook("Notification", ["notification_type": "permission_prompt"])
            app.wait(1)
            #expect(app.model.items.first?.status == status)
            app.model.dismiss(try #require(app.model.items.first))
        }
    }

    @Test func aRunShowsItsProgressAndItsEnd() throws {
        let app = try App()
        let item = try app.add(.question, "Q", question: "OK?")
        try app.store.move(item.id, from: .open, to: .continuing)
        app.wait(1)
        #expect(app.model.items.first?.status == "Working…")
        try app.store.failRun(item.id, marker: "Couldn't continue")
        app.wait(1)
        #expect(app.model.items.first?.status == "Couldn't continue")
    }

    @Test func theArrowAppearsOnlyWhenThereIsMore() throws {
        let app = try App()
        #expect(try !app.add(.todo, "Plain").hasMore)
        #expect(try app.add(.todo, "With a link", link: "https://example.com").hasMore)
        try app.hook("UserPromptSubmit", ["prompt": "Fix the login"])
        #expect(try app.add(.review, "Named").origin == "Claude, tmp: Fix the login")
    }
}
```

Run: `swift build --build-tests --disable-sandbox`
Expected: errors such as "value of type 'Item' has no member 'status'".

- [ ] **Step 2: Write the code**

Create `Sources/TodoNote/Style.swift`:

```swift
import SwiftUI
import TodoCore

/// Classic Mac Stickies. The colors are the same in light and dark mode.
enum Style {
    static let paper = Color(hex: 0xFEF49C)
    static let bar = Color(hex: 0xF7E15A)
    static let border = Color(hex: 0xC9B53A)
    static let ink = Color(hex: 0x412402)
    static let faded = Color(hex: 0x633806)
    static let width: CGFloat = 240

    /// Uses the system font by itself if Geneva is missing.
    static func font(_ size: CGFloat) -> Font { .custom("Geneva", fixedSize: size) }
}

private extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Item {
    var status: String {
        if state == .continuing { return "Working…" }
        if let marker { return marker }
        return switch kind {
        case .permission: toolName == "AskUserQuestion" ? "needs your answer" : "needs permission"
        case .question: "needs your yes"
        case .review: "ready to review"
        case .todo: "to do"
        }
    }

    /// The agent and chat, for example "Claude, Landing page".
    var origin: String { [agent.name, chatName].compactMap(\.self).joined(separator: ", ") }

    /// Whether the dialog has something the row does not. A request's dialog is where it can be dismissed.
    var hasMore: Bool { kind == .permission || question != nil || details != nil || prompt != nil || link != nil }
}

/// A button that looks like ink on paper.
struct PaperButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Style.font(11))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(configuration.isPressed ? Style.border : Style.bar)
            .border(Style.faded)
            .contentShape(Rectangle())
    }
}
```

Create `Sources/TodoNote/NoteView.swift`:

```swift
import SwiftUI
import TodoCore

struct NoteView: View {
    let model: NoteModel
    /// Rolling up and moving make no sense for a note that hangs from the menu bar.
    var isAttached: Bool { model.settings.place == .menuBar }
    var onResize: (CGSize) -> Void = { _ in }

    private static let longList = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            if isAttached || !model.settings.isRolledUp { content }
        }
        .frame(width: Style.width)
        .background(Style.paper)
        .border(Style.border)
        .font(Style.font(13))
        .foregroundStyle(Style.ink)
        .environment(\.colorScheme, .light)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
    }

    private var topBar: some View {
        HStack {
            Rectangle().fill(.clear).frame(width: 9, height: 9).border(Style.faded)
            Spacer()
            Text(verbatim: "\(model.waitingCount) waiting")
        }
        .font(Style.font(11))
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Style.bar)
        .overlay(alignment: .bottom) { Style.border.frame(height: 1) }
        .overlay { if !isAttached { DragHandle { model.settings.isRolledUp.toggle() } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Todo Note, \(model.waitingCount) waiting")
        .accessibilityAction(named: model.settings.isRolledUp ? "Unroll" : "Roll up") {
            if !isAttached { model.settings.isRolledUp.toggle() }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.items.isEmpty {
                Text(verbatim: "Nothing waiting.").foregroundStyle(Style.faded).padding(.vertical, 5)
            } else if model.shownItems.count > Self.longList {
                ScrollView { rows }.frame(height: 480)
            } else {
                rows
            }
            if model.items.count > NoteModel.shortList {
                Button(model.isExpanded ? "Show less" : "+\(model.hiddenCount) more") { model.isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .font(Style.font(11))
                    .foregroundStyle(Style.faded)
                    .padding(.top, 5)
            }
            if let notice = model.notice {
                Button { model.dismissNotice() } label: {
                    Text(verbatim: notice).font(Style.font(11)).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(5).background(Style.bar).border(Style.border).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Dismisses this message")
                .padding(.top, 6)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 10, trailing: 10))
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.shownItems, id: \.id) { ItemRow(model: model, item: $0) }
        }
    }
}

struct ItemRow: View {
    let model: NoteModel
    let item: Item

    private var isApproved: Bool { model.approvals[item.id] != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            box
            Button { model.open(item) } label: { text }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(item.title). \(item.origin), \(item.status)"))
                .accessibilityHint(item.kind == .todo ? "Shows details" : "Opens the chat")
            if isApproved {
                Button("Undo") { model.undo(item) }.buttonStyle(PaperButton()).accessibilityLabel(Text(verbatim: "Undo approving \(item.title)"))
            } else if item.hasMore {
                Button { model.detailID = item.id } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .frame(width: 16, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Details of \(item.title)"))
            }
        }
        .padding(.vertical, 5)
        .popover(isPresented: Binding { model.detailID == item.id } set: { if !$0 { model.detailID = nil } },
                 arrowEdge: .leading) { DetailView(model: model, item: item) }
    }

    /// A request can only be answered in the agent's own app, so it has no box, only the space for one.
    @ViewBuilder private var box: some View {
        if item.kind != .permission, item.state == .open {
            Button { isApproved ? model.undo(item) : model.approve(item) } label: {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(isApproved ? 1 : 0)
                    .frame(width: 15, height: 15).border(Style.faded).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .help(model.willContinue(item) ? "Approve, and tell \(item.agent.name) to go ahead" : "Approve")
            .accessibilityLabel(Text(verbatim: model.willContinue(item)
                ? "Approve \(item.title), and tell \(item.agent.name) to go ahead" : "Approve \(item.title)"))
        } else {
            Color.clear.frame(width: 15, height: 15)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title).strikethrough(isApproved).lineLimit(3)
            // Approving sends this to the agent, so it is shown word for word.
            if model.willContinue(item), let question = item.question, question != item.title {
                Text(verbatim: question).font(Style.font(11))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(item.agent.name), \(item.status)")
                // The Claude app cannot be sent to an exact chat, so its name has to be readable here.
                if item.kind != .todo, let chatName = item.chatName {
                    Text(verbatim: chatName).lineLimit(1).truncationMode(.tail)
                }
            }
            .font(Style.font(11))
            .foregroundStyle(Style.faded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}

/// Moves the window, and rolls it up on a double-click.
private struct DragHandle: NSViewRepresentable {
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) { view.onDoubleClick = onDoubleClick }

    final class Handle: NSView {
        var onDoubleClick: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { onDoubleClick() } else { window?.performDrag(with: event) }
        }
    }
}
```

Create `Sources/TodoNote/DetailView.swift`:

```swift
import SwiftUI
import TodoCore

/// The mini dialog. Everything in it came from an agent, so it is shown as plain text.
struct DetailView: View {
    let model: NoteModel
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.title).font(Style.font(14)).fixedSize(horizontal: false, vertical: true)
            if let question = item.question, question != item.title {
                Text(verbatim: question).fixedSize(horizontal: false, vertical: true)
            }
            if let details = item.details { block(details) }
            if let prompt = item.prompt {
                block(prompt, title: "Prompt")
                Button("Copy prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                }
            }
            if let link = item.link {
                Text(verbatim: link).font(Style.font(11)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Button(link.hasPrefix("/") ? "Show file" : "Open link") { model.openLink(item) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.origin)
                Text(verbatim: item.folder).lineLimit(2).truncationMode(.middle)
            }
            .font(Style.font(11))
            .foregroundStyle(Style.faded)
            HStack {
                Button("Open chat") { model.openChat(item) }
                if item.agent == .claude, item.chat != nil { Button("Open in terminal") { model.openInTerminal(item) } }
                Spacer()
                if item.kind == .permission {
                    Button("Dismiss") { model.dismiss(item) }.help("Takes this off the note without answering it")
                } else if item.state == .open {
                    Button("Approve") { model.approve(item) }
                }
            }
        }
        .buttonStyle(PaperButton())
        .font(Style.font(12))
        .foregroundStyle(Style.ink)
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(Style.paper)
        .environment(\.colorScheme, .light)
    }

    /// Long text scrolls. Short text takes only the room it needs.
    private func block(_ text: String, title: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title { Text(verbatim: title).font(Style.font(11)).foregroundStyle(Style.faded) }
            ViewThatFits(in: .vertical) {
                plain(text)
                ScrollView { plain(text) }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ text: String) -> some View {
        Text(verbatim: text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
```

- [ ] **Step 3: Run the tests**

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter AppTests`
Expected: `30 tests in 5 suites passed`, without warnings.

- [ ] **Step 4: Look at it**

This renders the note to pictures without showing a window. It is throwaway: do not commit it. Create `Tests/AppTests/RenderProbe.swift`:

```swift
import AppKit
import SwiftUI
import Testing
import TodoCore
@testable import TodoNote

@MainActor
struct RenderProbe {
    func save(_ view: some View, _ name: String) throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.2)
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-pictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(name).png")
        try rep.representation(using: .png, properties: [:])!.write(to: file)
        print("PICTURE \(file.path)")
    }

    @Test func render() throws {
        let app = try App()
        try save(NoteView(model: app.model), "1-empty")
        try app.hook("UserPromptSubmit", ["prompt": "Build me a landing page for the spring sale", "cwd": "/Users/me/site"])
        try app.hook("UserPromptSubmit", ["prompt": "Fix the login", "cwd": "/Users/me/shop"], chat: codexChat)
        let q = try app.add(.question, "Send the proposal?", question: "Shall I send the finished proposal to Dana at Acme now, with the price of 4,200 euros?")
        _ = try app.add(.review, "Check login fix on the staging site before it goes live tomorrow", chat: codexChat)
        for n in 1...3 { _ = try app.add(.todo, "Create client proposal \(n)", chat: codexChat) }
        let long = try app.store.add(Draft(kind: .todo, title: "Write the spring newsletter", details: "The draft is ready.\nPick a subject line and check the *three* links.",
            prompt: String(repeating: "Write a newsletter about the spring sale. Keep it short, friendly and plain. ", count: 12), link: "https://example.com/newsletter/draft?id=4711"), agent: .claude, folder: "/Users/me/site")
        for n in 4...5 { _ = try app.add(.todo, "Another \(n)", chat: codexChat) }
        try save(NoteView(model: app.model), "2-list")
        app.settings.continuesAfterApprove = true
        app.model.approve(app.model.items.first { $0.kind == .review }!)
        try save(NoteView(model: app.model), "3-approved-continue")
        app.model.isExpanded = true
        app.desktop.installed = []; app.model.openChat(q)
        try save(NoteView(model: app.model), "4-expanded-notice")
        app.settings.isRolledUp = true
        try save(NoteView(model: app.model), "5-rolled")
        try save(DetailView(model: app.model, item: app.model.items.first { $0.id == long }!), "6-dialog")
        try save(DetailView(model: app.model, item: q), "7-dialog-question")
    }
}
```

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter RenderProbe`, and look at each picture in the folder it prints.

Expected: a pale yellow note with a darker top bar reading "8 waiting" and a small square at its left; empty boxes before each title; the agent and status in smaller brown text, and the chat's name below that; "+2 more" at the bottom. An approved row is crossed off with a check mark and an Undo button. Nothing is cut off or overlapping.

Then delete the probe: `rm Tests/AppTests/RenderProbe.swift`

- [ ] **Step 5: Commit**

```bash
git add Sources/TodoNote Tests/AppTests && git commit -m "feat: draw the note and its dialog" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 6: Connecting agents

**Files:**
- Create: `Sources/TodoNote/AgentSettings.swift`, `Sources/TodoNote/Connector.swift`, `Sources/TodoNote/ConnectView.swift`
- Test: `Tests/AppTests/ConnectorTests.swift`

**Interfaces:**
- Consumes: `Command`, `Agent.executable(in:)`, `LoginShell.searchPath()`, `shellQuoted`, `Settings`, and in tests `App`
- Produces:
  - `AgentSettings(agent:)` with `adding(helper:to:)`, `removing(from:)`, `isPresent(in:)`
  - `Connector(agent:helper:searchPath:home:now:)` with `connect() async throws`, `disconnect() async throws`, `isConnected`, `connectingChanges`, `disconnectingChanges`
  - `ConnectWindow(settings:)` with `show() async`

- [ ] **Step 1: Write the failing tests**

Create `Tests/AppTests/ConnectorTests.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

/// Editing the agents' settings text.
struct AgentSettingsTests {
    private let helper = "/Applications/TodoNote.app/Contents/Helpers/todo-note"
    private let existing = """
        {
          "model": "opus",
          "zebra": 1.5,
          "hooks": {
            "Stop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "say done"
                  }
                ]
              }
            ]
          },
          "permissions": {
            "deny": [
              "Read(.env)"
            ],
            "allow": [
              "Bash(ls:*)"
            ]
          },
          "apple": null
        }

        """

    @Test(arguments: [Agent.claude, .codex])
    func disconnectingUndoesConnecting(agent: Agent) throws {
        let settings = AgentSettings(agent: agent)
        let connected = try settings.adding(helper: helper, to: existing)
        #expect(!settings.isPresent(in: existing))
        #expect(settings.isPresent(in: connected))
        #expect(connected.contains("say done"))
        #expect(try settings.removing(from: connected) == existing)
    }

    @Test func addsEveryEventOnceHoweverOftenItConnects() throws {
        let settings = AgentSettings(agent: .claude)
        let old = try settings.adding(helper: "/old/place/todo-note", to: existing)
        let text = try settings.adding(helper: helper, to: old)
        #expect(!text.contains("/old/place"))
        #expect(text.components(separatedBy: "'\(helper)' hook claude").count - 1 == 7)
        #expect(text.components(separatedBy: "mcp__todo-note__*").count - 1 == 1)
        for event in ["UserPromptSubmit", "PermissionRequest", "Notification", "PostToolUse", "PostToolUseFailure", "Stop", "Interrupt"] {
            #expect(text.contains("\"\(event)\": ["))
        }
    }

    @Test func givesCodexTimeForItsInterruptHook() throws {
        let text = try AgentSettings(agent: .codex).adding(helper: helper, to: "")
        let hooks = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [[String: Any]]]])["hooks"]
        let interrupt = try #require((hooks?["Interrupt"]?.first?["hooks"] as? [[String: Any]])?.first)
        #expect(interrupt["timeout"] as? Int == 3)
        #expect(interrupt["command"] as? String == "'\(helper)' hook codex")
        #expect(Set(hooks?.keys.map(\.self) ?? []) == ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt"])
        #expect(!text.contains("mcp__"))
    }

    @Test func keepsAnotherHookInTheSameGroup() throws {
        let text = """
            {
              "hooks": {
                "Stop": [
                  {
                    "hooks": [
                      {
                        "type": "command",
                        "command": "/x/todo-note hook claude"
                      },
                      {
                        "type": "command",
                        "command": "say todo-note"
                      }
                    ]
                  }
                ]
              }
            }
            """
        let result = try AgentSettings(agent: .claude).removing(from: text)
        #expect(result.contains("say todo-note"))
        #expect(!result.contains("/x/todo-note"))
    }

    @Test(arguments: ["{ not json", "[]", "null", #"{"hooks": []}"#, #"{"hooks": {"Stop": {}}}"#, #"{"permissions": {"allow": "x"}}"#])
    func refusesSettingsItDoesNotUnderstand(text: String) {
        #expect(throws: AgentSettings.Unreadable.self) { try AgentSettings(agent: .claude).adding(helper: helper, to: text) }
    }
}

/// The whole connection, in a temporary home folder with a stand-in for the agent's command.
@MainActor
struct ConnectorTests {
    /// Like the real one: `mcp add` writes the server, and refuses to do it twice.
    private let standIn = #"""
        echo "$*" >> "$ARGS"
        case "$1 $2" in
          "mcp add") grep -q todo-note "$HOME/$FILE" 2>/dev/null && exit 1
            printf '[mcp_servers.todo-note]\ncommand = "x"\n' >> "$HOME/$FILE" ;;
          "mcp remove") grep -q todo-note "$HOME/$FILE" 2>/dev/null || exit 1
            printf 'kept = true\n' > "$HOME/$FILE" ;;
        esac
        """#

    private func setUp(_ agent: Agent) throws -> (app: App, connector: Connector) {
        let app = try App()
        let file = agent == .claude ? ".claude.json" : ".codex/config.toml"
        try app.standIn(for: agent, "FILE='\(file)'\n" + standIn)
        let helper = app.folder.appending(path: "todo-note")
        _ = FileManager.default.createFile(atPath: helper.path, contents: nil, attributes: [.posixPermissions: 0o755])
        let home = app.folder.appending(path: "home")
        for folder in [".claude", ".codex"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        return (app, Connector(agent: agent, helper: helper.path, searchPath: app.settings.searchPath, home: home,
                               now: { Date(timeIntervalSince1970: 1_800_000_000) }))
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func connectsClaudeAndDisconnectsIt() async throws {
        let (app, connector) = try setUp(.claude)
        try #"{"model": "opus"}"#.write(to: connector.hooksFile, atomically: true, encoding: .utf8)
        #expect(!connector.isConnected)
        try await connector.connect()
        #expect(connector.isConnected)
        let text = try String(contentsOf: connector.hooksFile, encoding: .utf8)
        #expect(text.contains("\"model\": \"opus\""))
        #expect(text.contains("mcp__todo-note__*"))
        let helper = connector.helper
        #expect(app.text("args") == """
            mcp remove --scope user todo-note
            mcp add --scope user todo-note -- \(helper) mcp claude

            """)
        let copies = try names(in: connector.home.appending(path: ".claude")).filter { $0.contains(".bak-") }
        #expect(copies.count == 1)
        #expect(copies.first?.hasPrefix("settings.json.bak-2027011") == true)

        try FileManager.default.removeItem(at: connector.home.appending(path: ".claude/\(copies[0])"))
        try await connector.disconnect()
        #expect(!connector.isConnected)
        #expect(try String(contentsOf: connector.hooksFile, encoding: .utf8).contains("todo-note") == false)
    }

    @Test func connectingCodexTwiceKeepsItsToolsAllowed() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder is deleted with it.
        try "kept = true\n".write(to: connector.serverFile, atomically: true, encoding: .utf8)
        try await connector.connect()
        for file in try names(in: connector.home.appending(path: ".codex")) where file.contains(".bak-") {
            try FileManager.default.removeItem(at: connector.home.appending(path: ".codex/\(file)"))
        }
        try await connector.connect()
        #expect(try String(contentsOf: connector.serverFile, encoding: .utf8) == """
            kept = true
            [mcp_servers.todo-note]
            default_tools_approval_mode = "approve"
            command = "x"

            """)
        #expect(connector.isConnected)
    }

    @Test func changesNothingWhenTheSettingsCannotBeRead() async throws {
        let (app, connector) = try setUp(.claude)
        try "{ broken".write(to: connector.hooksFile, atomically: true, encoding: .utf8)
        await #expect(throws: Connector.Problem.self) { try await connector.connect() }
        #expect(try String(contentsOf: connector.hooksFile, encoding: .utf8) == "{ broken")
        #expect(app.text("args") == nil)
        #expect(try names(in: connector.home.appending(path: ".claude")) == ["settings.json"])
    }

    @Test func addsNoHooksWhenTheAgentsCommandFails() async throws {
        let (app, connector) = try setUp(.claude)
        try app.standIn(for: .claude, "exit 1")
        await #expect(throws: Connector.Problem.self) { try await connector.connect() }
        #expect(!connector.isConnected)
    }

    @Test func keepsALinkedSettingsFileAndItsPermissions() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }
        let real = connector.home.appending(path: "dotfiles.json")
        _ = FileManager.default.createFile(atPath: real.path, contents: Data("{}".utf8), attributes: [.posixPermissions: 0o640])
        try FileManager.default.createSymbolicLink(at: connector.hooksFile, withDestinationURL: real)
        try await connector.connect()
        #expect(try String(contentsOf: real, encoding: .utf8).contains("hook claude"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: connector.hooksFile.path) == real.path)
        #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
    }

    @Test func saysExactlyWhatItWillChange() throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }
        let text = connector.connectingChanges.joined(separator: "\n")
        #expect(text.contains("codex mcp add todo-note -- \(connector.helper) mcp codex"))
        #expect(text.contains("~/.codex/hooks.json"))
        #expect(text.contains("~/.codex/config.toml"))
    }
}
```

Run: `swift build --build-tests --disable-sandbox`
Expected: errors such as "cannot find type 'Connector' in scope".

- [ ] **Step 2: Write the code**

Create `Sources/TodoNote/AgentSettings.swift`:

```swift
import Foundation
import JavaScriptCore
import TodoCore

/// Adds Todo Note's own entries to an agent's JSON settings, and takes them out again.
/// JavaScript does the editing because, unlike Foundation, it keeps everything else in its order.
struct AgentSettings {
    struct Unreadable: Error, CustomStringConvertible { let description: String }

    let agent: Agent

    /// Every event the helper handles. See "Hooks" in the design.
    var events: [String] {
        let both = ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt"]
        return agent == .claude ? both + ["Notification", "PostToolUseFailure"] : both
    }

    /// Lets Claude use the note's two tools without asking. Codex keeps this setting elsewhere.
    var rule: String? { agent == .claude ? "mcp__todo-note__*" : nil }

    func adding(helper: String, to text: String) throws -> String { try edit(text, command: command(helper)) }

    func removing(from text: String) throws -> String { try edit(text, command: nil) }

    func isPresent(in text: String) -> Bool { (try? removing(from: text)).map { $0 != text } ?? false }

    func command(_ helper: String) -> String { "\(shellQuoted(helper)) hook \(agent.rawValue)" }

    private func edit(_ text: String, command: String?) throws -> String {
        guard let context = JSContext() else { throw Unreadable(description: "JavaScript is not available") }
        // Codex stops an Interrupt hook after 1 second unless it is given more.
        let timeouts = agent == .codex ? ["Interrupt": 3] : [:]
        let result = context.evaluateScript(Self.script)?
            .call(withArguments: [text, command ?? NSNull(), events, timeouts, rule ?? NSNull()])
        if let problem = context.exception { throw Unreadable(description: problem.toString()) }
        guard let result, result.isString else { throw Unreadable(description: "no result") }
        return result.toString()
    }

    private static let script = #"""
        (function (text, command, events, timeouts, rule) {
          const isObject = value => value !== null && typeof value === "object" && !Array.isArray(value);
          const isOurs = hook => isObject(hook) && /\/todo-note'? hook (claude|codex)$/.test(hook.command);
          const expect = (isFine, name) => { if (!isFine) throw new Error(name + " is not in the expected form"); };

          const settings = text.trim() === "" ? {} : JSON.parse(text);
          expect(isObject(settings), "The file");
          expect(settings.hooks === undefined || isObject(settings.hooks), "hooks");
          expect(settings.permissions === undefined || isObject(settings.permissions), "permissions");
          let changed = false;

          const hooks = settings.hooks ?? {};
          for (const [event, groups] of Object.entries(hooks)) {
            if (!Array.isArray(groups)) { expect(!events.includes(event), "hooks." + event); continue; }
            const kept = groups.flatMap(group => {
              if (!isObject(group) || !Array.isArray(group.hooks) || !group.hooks.some(isOurs)) return [group];
              changed = true;
              const others = group.hooks.filter(hook => !isOurs(hook));
              return others.length ? [{ ...group, hooks: others }] : [];
            });
            if (kept.length || !groups.length) hooks[event] = kept; else delete hooks[event];
          }
          const permissions = settings.permissions ?? {};
          expect(permissions.allow === undefined || Array.isArray(permissions.allow), "permissions.allow");
          if (rule !== null && permissions.allow?.includes(rule)) {
            changed = true;
            permissions.allow = permissions.allow.filter(other => other !== rule);
            if (!permissions.allow.length) delete permissions.allow;
          }

          if (command !== null) {
            changed = true;
            for (const event of events) {
              const hook = { type: "command", command };
              if (timeouts[event]) hook.timeout = timeouts[event];
              hooks[event] = [...(hooks[event] ?? []), { hooks: [hook] }];
            }
            if (rule !== null) permissions.allow = [...(permissions.allow ?? []), rule];
          }
          if (!changed) return text;

          for (const [name, value] of Object.entries({ hooks, permissions })) {
            if (Object.keys(value).length) settings[name] = value; else delete settings[name];
          }
          return JSON.stringify(settings, null, 2) + (text === "" || text.endsWith("\n") ? "\n" : "");
        })
        """#
}
```

Create `Sources/TodoNote/Connector.swift`:

```swift
import Foundation
import TodoCore

/// Connects one agent to the note, and disconnects it.
struct Connector: Sendable {
    struct Problem: Error, CustomStringConvertible { let description: String }

    let agent: Agent
    /// The full path of `todo-note` inside the app.
    let helper: String
    let searchPath: String
    var home = URL.homeDirectory
    var now: @Sendable () -> Date = { Date() }

    private var settings: AgentSettings { AgentSettings(agent: agent) }

    /// Where the hooks go. This app edits it.
    var hooksFile: URL { home.appending(path: agent == .claude ? ".claude/settings.json" : ".codex/hooks.json") }
    /// Where the agent's own command saves the MCP server.
    var serverFile: URL { home.appending(path: agent == .claude ? ".claude.json" : ".codex/config.toml") }

    var isConnected: Bool { (try? read(hooksFile)).map(settings.isPresent) ?? false }

    private var addArguments: [String] {
        (agent == .claude ? ["mcp", "add", "--scope", "user"] : ["mcp", "add"])
            + ["todo-note", "--", helper, "mcp", agent.rawValue]
    }
    private var removeArguments: [String] {
        (agent == .claude ? ["mcp", "remove", "--scope", "user"] : ["mcp", "remove"]) + ["todo-note"]
    }

    // MARK: What the user is asked to confirm

    var connectingChanges: [String] {
        let events = settings.events.joined(separator: ", ")
        let allowing = settings.rule.map { "In \(shown(hooksFile)), allow \($0) without asking." }
            ?? "In \(shown(serverFile)), let Todo Note's own two tools run without asking."
        return [
            "Run: \(agent.rawValue) \(addArguments.joined(separator: " "))",
            "In \(shown(hooksFile)), run \(settings.command(helper)) on these events: \(events).",
            allowing,
            "Before that, save a copy of each file next to it, ending in .bak and the time.",
        ]
    }

    var disconnectingChanges: [String] {
        [
            "Run: \(agent.rawValue) \(removeArguments.joined(separator: " "))",
            "In \(shown(hooksFile)), take out Todo Note's own entries. Everything else stays.",
            "Before that, save a copy of each file next to it, ending in .bak and the time.",
        ]
    }

    private func shown(_ file: URL) -> String { file.path.replacing(home.path, with: "~", maxReplacements: 1) }

    // MARK: Making the changes

    func connect() async throws {
        guard FileManager.default.isExecutableFile(atPath: helper) else {
            throw Problem(description: "Todo Note's helper is missing. Build the app again.")
        }
        try await change({ try settings.adding(helper: helper, to: $0) }) {
            // The agent refuses to add a name twice, and an earlier one can point to another copy of the app.
            _ = try? await run(removeArguments)
            try await run(addArguments)
            if agent == .codex { try allowToolsInCodex() }
        }
    }

    func disconnect() async throws {
        try await change(settings.removing) { _ = try? await run(removeArguments) }
    }

    /// Nothing is changed unless the settings can be read, and there are copies of both files.
    private func change(_ edit: (String) throws -> String, server: () async throws -> Void) async throws {
        do {
            _ = try edit(read(hooksFile))
        } catch {
            throw Problem(description: "\(shown(hooksFile)) can't be read, so nothing was changed. (\(error))")
        }
        for file in [serverFile, hooksFile] { try backUp(file) }
        try await server()
        // Read again: the agent may have saved its settings in the meantime.
        try write(edit(read(hooksFile)), to: hooksFile)
    }

    private func run(_ arguments: [String]) async throws {
        guard let executable = agent.executable(in: searchPath) else {
            throw Problem(description: "The \(agent.rawValue) command wasn't found.")
        }
        do {
            _ = try await Command(executable: executable, arguments: arguments, folder: home, searchPath: searchPath,
                                  environment: ["HOME": home.path]).run(limit: 30)
        } catch {
            throw Problem(description: "\(agent.rawValue) \(arguments.prefix(2).joined(separator: " ")) failed: \(error)")
        }
    }

    /// Codex has no command for this, so the line goes under the heading Codex has just written.
    private func allowToolsInCodex() throws {
        let heading = "[mcp_servers.todo-note]\n"
        let text = try read(serverFile)
        guard text.contains(heading) else {
            throw Problem(description: "Todo Note is missing from \(shown(serverFile)).")
        }
        try write(text.replacing(heading, with: heading + "default_tools_approval_mode = \"approve\"\n", maxReplacements: 1),
                  to: serverFile)
    }

    // MARK: Files

    /// A missing file counts as empty.
    private func read(_ file: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8)
    }

    private func backUp(_ file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let stamp = now().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                              timeZone: .current, calendar: .init(identifier: .gregorian)))
        let source = file.resolvingSymlinksInPath()
        try FileManager.default.copyItem(at: source, to: URL(filePath: file.path + ".bak-\(stamp)"))
    }

    private func write(_ text: String, to file: URL) throws {
        let files = FileManager.default
        // Follows a link instead of replacing it with a file.
        let target = file.resolvingSymlinksInPath()
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let permissions = try? files.attributesOfItem(atPath: target.path)[.posixPermissions]
        try Data(text.utf8).write(to: target, options: .atomic)
        try files.setAttributes([.posixPermissions: permissions ?? 0o600], ofItemAtPath: target.path)
    }
}
```

Create `Sources/TodoNote/ConnectView.swift`:

```swift
import AppKit
import SwiftUI
import TodoCore

/// What the Connect agents window shows for one agent.
@MainActor @Observable
final class Connection: Identifiable {
    enum Step { case connect, disconnect }

    let agent: Agent
    private let settings: Settings
    private(set) var isConnected = false
    private(set) var isWorking = false
    private(set) var message: String?
    /// The change waiting for the user's yes.
    var step: Step?

    init(agent: Agent, settings: Settings) {
        self.agent = agent
        self.settings = settings
        refresh()
    }

    private var connector: Connector {
        Connector(agent: agent, helper: Bundle.main.bundleURL.appending(path: "Contents/Helpers/todo-note").path,
                  searchPath: settings.searchPath)
    }

    var isInstalled: Bool { agent.executable(in: settings.searchPath) != nil }

    var changes: [String] {
        switch step {
        case .connect: connector.connectingChanges
        case .disconnect: connector.disconnectingChanges
        case nil: []
        }
    }

    func refresh() { isConnected = connector.isConnected }

    func confirm() async {
        guard let step else { return }
        self.step = nil
        isWorking = true
        defer { isWorking = false; refresh() }
        do {
            switch step {
            case .connect:
                try await connector.connect()
                message = agent == .claude
                    ? "Connected. New chats will use the note."
                    : "Connected. Codex runs new hooks only after you allow them: type /hooks in Codex and trust Todo Note's."
            case .disconnect:
                try await connector.disconnect()
                message = "Disconnected."
            }
        } catch {
            message = "\(error)"
        }
    }
}

struct ConnectView: View {
    let connections: [Connection]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(connections) { AgentSection(connection: $0) }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        .fixedSize()
    }
}

private struct AgentSection: View {
    @Bindable var connection: Connection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: connection.agent.name).font(.headline)
                Text(connection.isConnected ? "Connected" : "Not connected").foregroundStyle(.secondary)
                Spacer()
                if connection.isWorking { ProgressView().controlSize(.small) }
                Button("Disconnect") { connection.step = .disconnect }.disabled(!connection.isConnected)
                Button("Connect") { connection.step = .connect }.disabled(!connection.isInstalled)
            }
            .disabled(connection.isWorking)
            if !connection.isInstalled {
                Text("The \(connection.agent.rawValue) command wasn't found.").foregroundStyle(.secondary)
            }
            if connection.step != nil {
                GroupBox("This will change") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(connection.changes, id: \.self) { change in
                            Text(verbatim: change).font(.callout).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            Spacer()
                            Button("Cancel") { connection.step = nil }
                            Button("Make these changes") { Task { await connection.confirm() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(6)
                }
            } else if let message = connection.message {
                Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
final class ConnectWindow {
    private let settings: Settings
    private var window: NSWindow?

    init(settings: Settings) { self.settings = settings }

    func show() async {
        // Looked up each time, so a command that has moved is found again.
        if let path = try? await LoginShell.searchPath() { settings.searchPath = path }
        let host = NSHostingController(rootView: ConnectView(
            connections: [Agent.claude, .codex].map { Connection(agent: $0, settings: settings) }))
        host.sizingOptions = [.preferredContentSize]
        let window = window ?? NSWindow(contentViewController: host)
        if self.window == nil {
            window.title = "Connect agents"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        } else {
            window.contentViewController = host
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
```

- [ ] **Step 3: Run the tests**

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter AppTests`
Expected: `41 tests in 7 suites passed`, without warnings.

- [ ] **Step 4: Try the real commands with a throwaway home folder**

The agents' real commands, but none of the user's settings. Throwaway: do not commit it. Create `Tests/AppTests/RealConnectProbe.swift`:

```swift
import Foundation
import Testing
import TodoCore
@testable import TodoNote

struct RealConnectProbe {
    @Test(arguments: [Agent.claude, .codex]) func connectsTwiceAndDisconnects(agent: Agent) async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appending(path: ".\(agent.rawValue)"), withIntermediateDirectories: true)
        // Any program will do as the helper: it is only named here, not run.
        let first = Connector(agent: agent, helper: "/usr/bin/true", searchPath: try await LoginShell.searchPath(), home: home)
        try await first.connect()
        var second = first
        second.now = { Date() + 60 }
        try await second.connect()
        let server = try String(contentsOf: first.serverFile, encoding: .utf8)
        #expect(server.contains("todo-note"))
        #expect(server.contains("/usr/bin/true"))
        if agent == .codex { #expect(server.contains("default_tools_approval_mode = \"approve\"")) }
        second.now = { Date() + 120 }
        try await second.disconnect()
        #expect(try !String(contentsOf: first.serverFile, encoding: .utf8).contains("/usr/bin/true"))
    }
}
```

Run: `swift build --build-tests --disable-sandbox`, then `swift test --skip-build --disable-sandbox --filter RealConnectProbe`
Expected: `1 test in 1 suite passed`. Then `rm Tests/AppTests/RealConnectProbe.swift`

- [ ] **Step 5: Commit**

```bash
git add Sources/TodoNote Tests/AppTests && git commit -m "feat: connect Claude Code and Codex to the note" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 7: The window and the app

**Files:**
- Create: `Sources/TodoNote/NoteWindow.swift`, `Sources/TodoNote/NoteMenu.swift`, `Sources/TodoNote/AppDelegate.swift`, `scripts/build-app.sh`
- Modify: `Sources/TodoNote/main.swift`
- Test: `Tests/AppTests/WindowTests.swift`

**Interfaces:**
- Consumes: `NoteModel`, `NoteView`, `Settings`, `Place`, `ConnectWindow`
- Produces: `.build/TodoNote.app`, and with `--install` also `/Applications/TodoNote.app`. The helper is at `Contents/Helpers/todo-note`.

- [ ] **Step 1: Write the failing tests**

Create `Tests/AppTests/WindowTests.swift`:

```swift
import Foundation
import Testing
@testable import TodoNote

/// Where the note goes. Screen coordinates start at the bottom left.
@MainActor
struct WindowTests {
    private let main = CGRect(x: 0, y: 0, width: 1_000, height: 800)
    private let second = CGRect(x: 1_000, y: 0, width: 1_000, height: 800)

    private func origin(_ corner: CGPoint?, height: CGFloat = 200) -> CGPoint {
        NoteWindow.origin(corner: corner, size: CGSize(width: 240, height: height), screens: [main, second])
    }

    @Test func startsAtTheTopRight() {
        #expect(origin(nil) == CGPoint(x: 740, y: 580))
    }

    @Test func returnsToWhereItWasLeft() {
        #expect(origin(CGPoint(x: 1_200, y: 700)) == CGPoint(x: 1_200, y: 500))
        #expect(origin(CGPoint(x: 1_200, y: 800)) == CGPoint(x: 1_200, y: 600))
    }

    @Test func comesBackWhenItsScreenIsGone() {
        #expect(origin(CGPoint(x: 5_000, y: 700)) == CGPoint(x: 740, y: 580))
    }

    @Test func staysOnTheScreen() {
        #expect(origin(CGPoint(x: 100, y: 150)) == CGPoint(x: 100, y: 0))
        #expect(origin(CGPoint(x: 1_900, y: 700)) == CGPoint(x: 1_760, y: 500))
        // Taller than the screen: the top bar is what has to stay in reach.
        #expect(origin(CGPoint(x: 100, y: 700), height: 900) == CGPoint(x: 100, y: -100))
    }

    @Test func remembersTheUsersChoices() throws {
        let name = "todo-note-tests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let defaults = try #require(UserDefaults(suiteName: name))
        let settings = Settings(defaults: defaults)
        #expect(settings.place == .onTop)
        #expect(!settings.continuesAfterApprove)
        #expect(settings.corner == nil)
        settings.place = .onDesktop
        settings.continuesAfterApprove = true
        settings.isRolledUp = true
        settings.corner = CGPoint(x: 12, y: 700)
        let next = Settings(defaults: defaults)
        #expect(next.place == .onDesktop)
        #expect(next.continuesAfterApprove)
        #expect(next.isRolledUp)
        #expect(next.corner == CGPoint(x: 12, y: 700))
    }
}
```

Run: `swift build --build-tests --disable-sandbox`
Expected: "cannot find 'NoteWindow' in scope".

- [ ] **Step 2: Write the code**

Create `Sources/TodoNote/NoteWindow.swift`:

```swift
import AppKit
import SwiftUI

/// Floats above other windows, or sits below them, without ever taking the focus from the app in use.
final class NotePanel: NSPanel {
    var makeMenu: () -> NSMenu = { NSMenu() }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Style.width, height: 60),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Todo Note"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
    }

    // Borderless windows refuse the keyboard by default, and the dialog needs it to copy text.
    override var canBecomeKey: Bool { true }

    // Caught here because SwiftUI's views would take the click before the window's own menu.
    override func sendEvent(_ event: NSEvent) {
        let isMenuClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        if isMenuClick, let contentView {
            NSMenu.popUpContextMenu(makeMenu(), with: event, for: contentView)
        } else {
            super.sendEvent(event)
        }
    }
}

/// Puts the note where the user wants it: on top, on the desktop, or under a menu bar icon.
@MainActor
final class NoteWindow: NSObject, NSWindowDelegate {
    let panel = NotePanel()
    private let model: NoteModel
    private let makeMenu: () -> NSMenu
    private var statusItem: NSStatusItem?
    private var clicksElsewhere: Any?

    init(model: NoteModel, makeMenu: @escaping () -> NSMenu) {
        self.model = model
        self.makeMenu = makeMenu
        super.init()
        panel.makeMenu = makeMenu
        panel.delegate = self
        let host = NSHostingView(rootView: NoteView(model: model) { [weak self] in self?.resize(to: $0) })
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
    }

    /// Call after the user picks another place.
    func applyPlace() {
        hideAttached()
        if model.settings.place == .menuBar {
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.orderOut(nil)
            if statusItem == nil { statusItem = newStatusItem() }
            updateCount()
        } else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            let isOnTop = model.settings.place == .onTop
            // One level below normal windows: above the desktop's icons, and still clickable.
            panel.level = isOnTop ? .floating : NSWindow.Level(NSWindow.Level.normal.rawValue - 1)
            panel.collectionBehavior = isOnTop
                ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .ignoresCycle]
            moveToCorner()
            panel.orderFrontRegardless()
        }
    }

    /// For when the user opens the app again while it is running.
    func show() {
        if model.settings.place == .menuBar { showAttached() } else { moveToCorner(); panel.orderFrontRegardless() }
    }

    func updateCount() {
        guard let button = statusItem?.button else { return }
        let count = model.waitingCount
        let title = count == 0 ? "" : " \(count)"
        if button.title != title { button.title = title }
        button.setAccessibilityLabel("Todo Note, \(count) waiting")
    }

    // MARK: Position

    /// Keeps the top left corner still while the note grows and shrinks.
    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, size != panel.frame.size else { return }
        let top = panel.frame.maxY
        panel.setFrame(CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        if model.settings.place == .menuBar { placeUnderIcon() } else { moveToCorner() }
    }

    private func moveToCorner() {
        let screens = NSScreen.screens.map(\.visibleFrame)
        panel.setFrameOrigin(Self.origin(corner: model.settings.corner, size: panel.frame.size, screens: screens))
    }

    /// The bottom left corner for a note whose top left is at `corner`. Without one, or if that screen is gone,
    /// the note goes to the top right of the main screen. A note that would hang off the screen is moved back.
    static func origin(corner: CGPoint?, size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let main = screens.first else { return .zero }
        let saved = corner.flatMap { corner in
            screens.first { $0.insetBy(dx: -1, dy: -1).contains(corner) }.map { (corner, $0) }
        }
        let (corner, screen) = saved ?? (CGPoint(x: main.maxX - size.width - 20, y: main.maxY - 20), main)
        let x = min(max(corner.x, screen.minX), max(screen.minX, screen.maxX - size.width))
        let y = min(max(corner.y - size.height, screen.minY), screen.maxY - size.height)
        return CGPoint(x: x, y: y)
    }

    /// Only the user's own drags are remembered, not the moves made to keep a tall note on the screen.
    func windowDidMove(_ notification: Notification) {
        guard model.settings.place != .menuBar, NSEvent.pressedMouseButtons & 1 == 1 else { return }
        let corner = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        if model.settings.corner != corner { model.settings.corner = corner }
    }

    // MARK: Menu bar

    private func newStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(clickedIcon)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        return item
    }

    @objc private func clickedIcon(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseDown {
            hideAttached()
            makeMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        } else if panel.isVisible {
            hideAttached()
        } else {
            showAttached()
        }
    }

    private func showAttached() {
        placeUnderIcon()
        panel.orderFrontRegardless()
        if clicksElsewhere == nil {
            clicksElsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideAttached() }
            }
        }
    }

    private func hideAttached() {
        if let clicksElsewhere { NSEvent.removeMonitor(clicksElsewhere) }
        clicksElsewhere = nil
        if statusItem != nil { panel.orderOut(nil) }
    }

    private func placeUnderIcon() {
        guard let icon = statusItem?.button?.window, let screen = icon.screen ?? NSScreen.main else { return }
        let size = panel.frame.size
        let x = min(max(icon.frame.minX, screen.visibleFrame.minX), screen.visibleFrame.maxX - size.width)
        panel.setFrameOrigin(CGPoint(x: x, y: icon.frame.minY - 4 - size.height))
    }
}
```

Create `Sources/TodoNote/NoteMenu.swift`:

```swift
import AppKit
import ServiceManagement

/// The right-click menu. It is built each time it opens, so its check marks are always right.
@MainActor
final class NoteMenu: NSObject {
    private let settings: Settings
    private let onPlace: () -> Void
    private let onConnect: () -> Void
    private let onProblem: (String) -> Void

    init(settings: Settings, onPlace: @escaping () -> Void, onConnect: @escaping () -> Void,
         onProblem: @escaping (String) -> Void) {
        self.settings = settings
        self.onPlace = onPlace
        self.onConnect = onConnect
        self.onProblem = onProblem
    }

    func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Where it lives"))
        for place in Place.allCases {
            let item = add(place.title, #selector(choosePlace), to: menu, isOn: settings.place == place)
            item.representedObject = place.rawValue
        }
        menu.addItem(.separator())
        add("Continue after approve", #selector(toggleContinue), to: menu, isOn: settings.continuesAfterApprove)
        add("Connect agents…", #selector(connect), to: menu)
        add("Open at login", #selector(toggleLogin), to: menu, isOn: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Todo Note", action: #selector(NSApplication.terminate), keyEquivalent: "")
        return menu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu, isOn: Bool = false) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    @objc private func choosePlace(_ item: NSMenuItem) {
        guard let place = (item.representedObject as? String).flatMap(Place.init) else { return }
        settings.place = place
        onPlace()
    }

    @objc private func toggleContinue() { settings.continuesAfterApprove.toggle() }

    @objc private func connect() { onConnect() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                // macOS can ask the user to allow it first.
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            onProblem("Open at login couldn't be changed: \(error.localizedDescription)")
        }
    }
}
```

Create `Sources/TodoNote/AppDelegate.swift`:

```swift
import AppKit
import TodoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: NoteModel
    private let connectWindow: ConnectWindow
    private var window: NoteWindow!
    private var menu: NoteMenu!
    private var timer: Timer?
    private var terminationSignal: (any DispatchSourceSignal)?

    override init() {
        // TODO_NOTE_HOME gives a trial its own note and settings, as it does for the helper.
        let home = ProcessInfo.processInfo.environment["TODO_NOTE_HOME"].map { URL(filePath: $0) }
        let settings = Settings(defaults: home == nil ? .standard : UserDefaults(suiteName: "local.todo-note.trial") ?? .standard)
        model = NoteModel(folder: home ?? .libraryDirectory.appending(path: "Application Support/TodoNote"), settings: settings)
        connectWindow = ConnectWindow(settings: settings)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = NoteMenu(settings: model.settings, onPlace: { [weak self] in self?.window.applyPlace() },
                        onConnect: { [connectWindow] in Task { await connectWindow.show() } },
                        onProblem: { [model] in model.report($0) })
        window = NoteWindow(model: model) { [menu] in menu!.make() }
        model.start()
        window.applyPlace()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.model.refresh()
                self?.window.updateCount()
            }
        }
        timer.tolerance = 0.2
        // Common modes, so the note keeps up while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // `kill` quits properly too, so that a running agent is stopped. The empty handler replaces the default
        // one, and unlike SIG_IGN it is not passed on to the agents.
        signal(SIGTERM) { _ in }
        terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // Not called directly: quitting waits for work on the main queue, which this handler would be blocking.
        terminationSignal?.setEventHandler { RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } } }
        terminationSignal?.resume()

        let settings = model.settings
        if settings.searchPath.isEmpty {
            Task { if let path = try? await LoginShell.searchPath() { settings.searchPath = path } }
        }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.show()
        return false
    }

    /// Waits until approvals are saved and running agents have stopped.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        timer?.invalidate()
        Task {
            await model.quit()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
```

Replace `Sources/TodoNote/main.swift`:

```swift
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
```

- [ ] **Step 3: Run all tests, one group per process**

Run: `swift build --build-tests --disable-sandbox`, then at the same time `swift test --skip-build --disable-sandbox --filter` with `TodoCoreTests`, `HelperTests`, and `AppTests`
Expected: `97 tests in 8 suites`, `19 tests in 2 suites`, and `46 tests in 8 suites` passed, without warnings.

- [ ] **Step 4: Write the build script**

Create `scripts/build-app.sh` and make it executable (`chmod +x scripts/build-app.sh`):

```bash
#!/bin/zsh
# Builds TodoNote.app. With --install, also copies it to /Applications.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --disable-sandbox
bin=$(swift build -c release --disable-sandbox --show-bin-path)
app=.build/TodoNote.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp "$bin/TodoNote" "$app/Contents/MacOS/TodoNote"
cp "$bin/todo-note" "$app/Contents/Helpers/todo-note"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.todo-note</string>
  <key>CFBundleName</key><string>Todo Note</string>
  <key>CFBundleExecutable</key><string>TodoNote</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app/Contents/Helpers/todo-note"
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  installed=/Applications/TodoNote.app
  if [[ -e "$installed" && "$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.todo-note ]]; then
    echo "$installed is a different app, so nothing was installed." >&2
    exit 1
  fi
  # The app quits properly when it is asked to stop, and needs a moment if an agent is running.
  if pkill -TERM -f "^$installed/Contents/MacOS/TodoNote"; then
    for _ in {1..50}; do pgrep -f "^$installed/Contents/MacOS/TodoNote" > /dev/null || break; sleep 0.2; done
  fi
  rm -rf "$installed"
  cp -R "$app" "$installed"
  echo "Installed $installed"
fi
```

- [ ] **Step 5: Run the real app for a few seconds in each place**

This shows a small note on the user's screen for about two seconds, three times. It uses its own note and settings.

Create `.build/windows.swift`:

```swift
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
for w in CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]] where w["kCGWindowOwnerPID"] as? Int == pid {
    let b = w["kCGWindowBounds"] as! [String: Double]
    print("layer \(w["kCGWindowLayer"]!) x \(b["X"]!) y \(b["Y"]!) w \(b["Width"]!) h \(b["Height"]!) onscreen \(w["kCGWindowIsOnscreen"] ?? 0)")
}
```

```bash
cd "/path/to/Sticky-Notes-MCP" && ./scripts/build-app.sh && codesign --verify --deep --strict .build/TodoNote.app && swiftc .build/windows.swift -o .build/windows || exit 1
export TODO_NOTE_HOME="$PWD/.build/window-trial"
for place in onTop onDesktop menuBar; do
  defaults write local.todo-note.trial place $place
  .build/TodoNote.app/Contents/MacOS/TodoNote & app=$!
  sleep 2; echo "$place"; .build/windows $app
  kill -TERM $app
  for _ in {1..40}; do kill -0 $app 2>/dev/null || break; sleep 0.1; done
  if kill -0 $app 2>/dev/null; then echo "STILL RUNNING"; kill -KILL $app; else wait $app; echo "quit with $?"; fi
done
defaults delete local.todo-note.trial; rm -r .build/window-trial .build/windows .build/windows.swift
```

Expected: `layer 3 … onscreen 1` for `onTop`, `layer -1 … onscreen 1` for `onDesktop`, and no 240-point window on screen for `menuBar`. Each one ends with `quit with 0` in well under a second.

- [ ] **Step 6: Commit**

```bash
git add Sources/TodoNote Tests/AppTests scripts && git commit -m "feat: put the note on the screen" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 8: Try it for real

With the user. They open the app and connect the agents themselves, because that changes their own settings.

**Files:**
- Modify: `docs/superpowers/specs/2026-12-23-experiment-results.md`
- Modify, only if Task 1 says so: `Sources/TodoNote/Opening.swift`, `Sources/TodoNote/NoteMenu.swift`, and the spec

**Interfaces:**
- Consumes: the app from Task 7 and the results of Task 1

- [ ] **Step 1: Apply the results of Task 1**

If either check failed, make the change its table names, run all tests, and commit.

- [ ] **Step 2: Install it**

```bash
cd "/path/to/Sticky-Notes-MCP" && ./scripts/build-app.sh --install
```

Expected: `Installed /Applications/TodoNote.app`. If it says that a different app is there, stop and ask the user.

- [ ] **Step 3: The user opens it and connects Claude**

Ask the user to open Todo Note from the Applications folder, right-click it, choose **Connect agents…**, read the list of changes, and confirm for Claude. Codex can be connected at the same time, but see Step 7.

- [ ] **Step 4: One full round trip with Claude**

Ask the user to start a new Code chat in the Claude app, in any project, and send: "Write a two-line welcome message to welcome.txt. I will need to check the wording before we use it."

| Check | Expected |
|---|---|
| Without being asked | A review appears with the chat's name |
| Clicking the row | The Claude app comes to the front |
| Clicking the arrow, then **Open in terminal** | Terminal opens in the right folder with that chat |
| Replying in the chat | The item disappears |
| Asking for something that needs permission, and waiting | A request appears after about 6 seconds and goes away after the answer |
| Clicking the box, then **Undo** | The item is crossed off and comes back |
| Clicking the box and waiting | The item disappears after 5 seconds |

- [ ] **Step 5: Continue after approve**

Skip this if Task 1 took the entry out of the menu. Ask the user to turn on **Continue after approve**, and to send in the same chat: "Add a question to my note asking whether you should add a third line to welcome.txt, then stop." Then they click the box.

Expected: the row shows the exact question, then "Working…", then a review with Claude's reply. If Claude was not allowed to change the file, the reply says so. That is a known limit, not a fault.

- [ ] **Step 6: By hand**

Ask the user to try these, and fix what does not work:

- Dragging the note, quitting, and opening it again: it is where it was.
- Double-clicking the top bar rolls it up and back.
- All three places in the menu, and clicking elsewhere closes the menu bar version.
- **Copy prompt**, **Show file**, and **Open link** in the dialog.
- **Open at login**: on, then check System Settings, General, Login Items.
- With VoiceOver (Command-F5), each box, row, and arrow says what it does.

- [ ] **Step 7: Codex, after its usage limit ends on 27 December 2026**

Part 2 can be finished without this step. Say plainly that it is still open.

1. Connect Codex in **Connect agents…**, type `/hooks` in Codex, and trust Todo Note's hooks.
2. In the ChatGPT desktop app, repeat Step 4 with a Codex chat. Clicking the row opens the exact chat, unless Task 1 said otherwise.
3. Deny a request, and let a subagent ask for one. Compare the events with the spec's table.

- [ ] **Step 8: Record the results and commit**

Add a "Trial with the app" section to the results file: what worked, what was changed, and what is still open.

```bash
git add docs Sources Tests && git commit -m "docs: record the trial with the app" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

## What the spec covers, and where

| Spec section | Task |
|---|---|
| Rules: approving, undo, one item per chat, no second review | 2 and 4 |
| Look, rows, empty note, six visible | 4 and 5 |
| Actions, mini dialog | 4 and 5 |
| Menu, three places, rolling up, open at login | 5 and 7 |
| Approve, toggle off and on, quitting, crash | 2, 3, and 4 |
| Connecting agents | 6, and for real in 8 |
| Privacy and safety: plain text, separate arguments, escaped script, allowed links | 3, 4, and 5 |
| When something goes wrong: damaged file, missing app or command | 2, 4, and 6 |
| App bundle with the helper inside | 7 |
| Test before building: experiments 2, 3, and 4 | 1 and 8 |
