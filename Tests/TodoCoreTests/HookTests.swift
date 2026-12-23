import Foundation
import Testing
@testable import TodoCore

struct HookTests {
    func result(_ id: String) -> [String: Any] {
        ["content": [["type": "text", "text": HookHandler.receipt(for: id)]]]
    }

    @Test(arguments: ["mcp__todo-note__add_item", "mcp__todo_note__add_item"])
    func attachesAnItemToTheChatThatAddedIt(tool: String) throws {
        let note = try Note()
        let id = try note.store.add(Draft(kind: .review, title: "Check"), agent: .claude, folder: "/elsewhere")
        try note.hook("PostToolUse", ["tool_name": tool, "tool_response": result(id)])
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

    @Test(arguments: ["mcp__todo-note__add_item", "mcp__todo_note__add_item"])
    func ignoresPermissionRequestsForItsOwnTools(tool: String) throws {
        let note = try Note()
        try note.hook("PermissionRequest", ["tool_name": tool])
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
