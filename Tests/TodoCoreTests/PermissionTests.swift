import Foundation
import Testing
@testable import TodoCore

struct PermissionTests {
    let codex = Chat(agent: .codex, id: chatA.id, folder: "/work/site")!

    @Test func oneRequestIsKeptPerToolAndSubagent() throws {
        let note = try Note()
        for (title, tool, subagent) in [("1", "Bash", nil), ("2", "Read", nil), ("3", "Bash", "a"), ("4", "Bash", "b"),
                                        ("5", "Bash", nil), ("6", "Bash", "a")] as [(String, String, String?)] {
            try note.store.addPermission(Draft(kind: .permission, title: title), tool: tool, subagent: subagent,
                                         chat: codex)
            note.wait(1)
        }
        let open = try note.store.items(folder: "/work/site", state: .open)
        // A replacement keeps the place of the request it replaces.
        #expect(open.map(\.title) == ["5", "2", "6", "4"])
        #expect(open.map(\.toolName) == ["Bash", "Read", "Bash", "Bash"])
    }

    @Test func onlyTheOldestVisibleRequestOfAChatShows() throws {
        let note = try Note()
        for tool in ["Bash", "Read"] {
            try note.hook("PermissionRequest", ["tool_name": tool], chat: codex)
            note.wait(1)
        }
        try note.hook("PermissionRequest", ["tool_name": "Edit"], chat: chatB)
        note.wait(20)
        try note.hook("Notification", ["notification_type": "permission_prompt"], chat: chatB)
        #expect(try note.titles() == ["Allow Bash?", "Allow Edit?"])
        try note.hook("PostToolUse", ["tool_name": "Bash"], chat: codex)
        #expect(try note.titles() == ["Allow Read?", "Allow Edit?"])
    }

    @Test func aHiddenRequestDoesNotCoverTheChatsOtherItem() throws {
        let note = try Note()
        try note.addFromTool(.review, "Check the page", to: chatA)
        try note.hook("PermissionRequest", ["tool_name": "Bash"])
        note.wait(60)
        #expect(try note.titles() == ["Check the page"])
        try note.hook("Notification", ["notification_type": "idle_prompt"])
        #expect(try note.titles() == ["Check the page"])
        try note.hook("Notification", ["notification_type": "permission_prompt"])
        #expect(try note.titles() == ["Allow Bash?"])
    }

    @Test func oldChatsAreDeletedWithTheirLastItems() throws {
        let note = try Note()
        try note.store.startTurn(chat: chatA, name: "Old, no items")
        try note.store.startTurn(chat: chatB, name: "Old, with an item")
        try note.addFromTool(.todo, "Keep", to: chatB)
        note.wait(29 * 86_400)
        let fresh = Chat(agent: .codex, id: chatA.id, folder: "/w")!
        try note.store.startTurn(chat: fresh, name: "Fresh")
        note.wait(2 * 86_400)
        try note.store.deleteOldItems()
        let names = try note.store.db.run("SELECT chat_name FROM chats ORDER BY chat_name")
        #expect(names.compactMap { $0["chat_name"]?.string } == ["Fresh", "Old, with an item"])
    }

    @Test func marksTheDatabaseVersion() throws {
        let note = try Note()
        #expect(try note.store.db.run("PRAGMA user_version").first?["user_version"]?.double == 3)
    }

    @Test func aFailedEventChangesNothing() throws {
        let note = try Note()
        try note.addFromTool(.question, "Send it?", to: chatA)
        // Makes the second change of the event fail after the first has run.
        try note.store.db.run("CREATE TRIGGER fail BEFORE UPDATE ON items BEGIN SELECT RAISE(ABORT, 'no'); END")
        #expect(throws: DatabaseError.self) { try note.hook("UserPromptSubmit", ["prompt": "yes"]) }
        #expect(try note.store.db.run("SELECT * FROM chats").isEmpty)
    }

    func ask(_ note: Note, _ question: String) throws {
        try note.hook("PermissionRequest", ["tool_name": "AskUserQuestion",
                                            "tool_input": ["questions": [["question": question]]]])
    }

    @Test func aSecondRequestForAToolKeepsTheFirstOnesWait() throws {
        let note = try Note()
        try ask(note, "First?")
        note.wait(2)
        try ask(note, "Second?")
        note.wait(4)
        try note.hook("Notification", ["notification_type": "permission_prompt"])
        let item = try #require(try note.store.visibleItems().first)
        #expect(item.title == "Second?")
        #expect(item.question == "Second?")
        #expect(item.createdAt == note.time - 6)
    }

    @Test(arguments: [Agent.claude, .codex])
    func aSecondRequestDoesNotHideAVisibleOne(agent: Agent) throws {
        let note = try Note()
        let chat = Chat(agent: agent, id: chatA.id, folder: chatA.folder)!
        try note.hook("PermissionRequest", ["tool_name": "Bash"], chat: chat)
        note.wait(10)
        try note.hook("Notification", ["notification_type": "permission_prompt"], chat: chat)
        #expect(try note.titles() == ["Allow Bash?"])
        try note.hook("PermissionRequest", ["tool_name": "Bash"], chat: chat)
        #expect(try note.titles() == ["Allow Bash?"])
    }

    @Test(arguments: [("Claude needs your permission to use Edit", "Allow Edit?"),
                      // The wording is not documented, so anything else reveals every waiting request.
                      ("Claude needs your permission to use Write", "Allow Bash?"),
                      ("Something else entirely", "Allow Bash?"), ("", "Allow Bash?")])
    func theNotificationsMessagePicksTheRequest(message: String, shows: String) throws {
        let note = try Note()
        try note.hook("PermissionRequest", ["tool_name": "Bash"])
        note.wait(1)
        try note.hook("PermissionRequest", ["tool_name": "Edit"])
        note.wait(6)
        try note.hook("Notification", ["notification_type": "permission_prompt", "message": message])
        #expect(try note.titles() == [shows])
    }

    @Test func aNamedRequestThatIsTooNewDoesNotHoldBackTheOthers() throws {
        let note = try Note()
        try note.hook("PermissionRequest", ["tool_name": "Bash"])
        note.wait(6)
        try note.hook("PermissionRequest", ["tool_name": "Edit"])
        try note.hook("Notification", ["notification_type": "permission_prompt",
                                       "message": "Claude needs your permission to use Edit"])
        #expect(try note.titles() == ["Allow Bash?"])
    }
}
