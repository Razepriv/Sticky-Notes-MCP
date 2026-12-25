import Foundation
import Synchronization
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

    @Test func remembersWhomAnItemIsFor() throws {
        let note = try Note()
        try note.store.add(Draft(kind: .todo, title: "Offer", whom: "Acme"), agent: .claude, folder: "/work/site")
        try note.store.add(Draft(kind: .todo, title: "Other", whom: " \n "), agent: .claude, folder: "/work/site")
        #expect(try note.store.visibleItems().map(\.whom) == ["Acme", nil])
        #expect(Draft(kind: .todo, title: "x", whom: String(repeating: "a", count: 90)).whom?.count == 60)
    }

    @Test func aNoteFromBeforeWhomIsKeptAndUpgraded() throws {
        let note = try Note()
        try note.store.add(Draft(kind: .todo, title: "Old"), agent: .claude, folder: "/work/site")
        // As the first version left it.
        try note.store.db.run("ALTER TABLE items DROP COLUMN whom")
        try note.store.db.run("ALTER TABLE items DROP COLUMN project")
        try note.store.db.run("PRAGMA user_version = 1")
        let upgraded = try Store(folder: note.folder, now: { note.time })
        #expect(try upgraded.visibleItems().map(\.title) == ["Old"])
        try upgraded.add(Draft(kind: .todo, title: "New", whom: "Acme"), agent: .claude, folder: "/work/site")
        #expect(try Store(folder: note.folder, now: { note.time }).visibleItems().compactMap(\.whom) == ["Acme"])
        #expect(try upgraded.visibleItems().map(\.project) == ["site", "site"])
    }

    @Test func aNoteFromBeforeProjectsIsKeptAndUpgraded() throws {
        let note = try Note()
        try note.store.add(Draft(kind: .todo, title: "Old", whom: "Acme"), agent: .claude, folder: "/w/site/.claude/worktrees/fix")
        try note.store.add(.review(of: "Done!\n**The login** works."), chat: chatA)
        try note.store.db.run("UPDATE items SET title = 'Done!' WHERE kind = 'review'")
        try note.store.db.run("ALTER TABLE items DROP COLUMN project")
        try note.store.db.run("PRAGMA user_version = 2")
        let items = try Store(folder: note.folder, now: { note.time }).visibleItems()
        #expect(items.map(\.title) == ["The login works", "Old"])
        #expect(items.last?.whom == "Acme" && items.last?.project == "site")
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
        try note.store.move(id, from: .open, to: .approved)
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
        try note.store.move(id, from: .open, to: .approved)
        try note.store.move(id, from: .approved, to: .open, marker: "Couldn't continue")
        #expect(try note.store.visibleItems().first?.marker == "Couldn't continue")
    }
}

extension StoreTests {
    @Test func severalStoresCanOpenAFreshFolderAtOnce() throws {
        for _ in 0..<50 {
            let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let failures = Mutex<[String]>([])
            DispatchQueue.concurrentPerform(iterations: 6) { _ in
                do {
                    let store = try Store(folder: folder)
                    _ = try store.add(Draft(kind: .todo, title: "Concurrent"), agent: .claude, folder: "/work")
                } catch {
                    failures.withLock { $0.append("\(error)") }
                }
            }
            #expect(failures.withLock { $0 }.isEmpty)
        }
    }
}
