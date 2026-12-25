import Foundation
import Testing
@testable import TodoCore

/// Events the agents really sent, replayed. Tests change only the loaded copy.
struct RecordedEventTests {
    let note: Note

    init() throws { note = try Note() }

    func load(_ name: String, _ changes: [String: Any] = [:]) throws -> [String: Any] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name).json")
        let event = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        return event.merging(changes) { $1 }
    }

    /// The fixtures come from different chats, so a story moves them all into one.
    let session = "ade87f59-f9fe-4a40-b8ab-b5e391f9ad95"

    func send(_ name: String, _ changes: [String: Any] = [:], without: [String] = []) throws {
        let agent: Agent = name.hasPrefix("codex/") ? .codex : .claude
        var event = try load(name, agent == .claude ? ["session_id": session] : [:])
        event.merge(changes) { $1 }
        for key in without { event[key] = nil }
        try HookHandler(store: note.store, agent: agent).handle(JSONSerialization.data(withJSONObject: event))
    }

    var chat: Chat { Chat(agent: .claude, id: session, folder: "/Users/me/project")! }

    /// What the Notification event does after a request has waited long enough.
    func waitForNotification() throws {
        note.wait(6)
        try send("claude/permission-still-waiting")
    }

    @Test func aDeniedRequestThatEndsTheTurnLeavesTheNote() throws {
        try send("claude/prompt")
        try send("claude/permission-request")
        try waitForNotification()
        #expect(try note.titles() == ["Run “touch made.txt”?"])
        try send("claude/permission-denied")
        #expect(try note.titles().isEmpty)
    }

    @Test func pressingStopForgetsTheTurn() throws {
        try send("claude/prompt")
        note.wait(300)
        try send("claude/stopped-by-user")
        // An automatic prompt would keep an earlier start, if there still were one.
        try send("claude/helper-reported")
        note.wait(10)
        try send("claude/stop")
        #expect(try note.titles().isEmpty)
    }

    @Test func anApprovedCommandThatFailsLeavesTheNote() throws {
        try send("claude/permission-request")
        try waitForNotification()
        #expect(try note.titles() == ["Run “touch made.txt”?"])
        try send("claude/tool-failed")
        #expect(try note.titles().isEmpty)
    }

    @Test(arguments: [(4.0, false), (5.0, true)])
    func aClaudeRequestStaysHiddenUntilTheNotification(age: Double, shows: Bool) throws {
        try send("claude/permission-request")
        note.wait(600)
        #expect(try note.titles().isEmpty)

        try send("claude/permission-still-waiting")
        #expect(try note.titles() == ["Run “touch made.txt”?"])
        try send("claude/tool-failed")

        try send("claude/permission-request")
        note.wait(age)
        try send("claude/permission-still-waiting")
        note.wait(600)
        #expect(try note.titles() == (shows ? ["Run “touch made.txt”?"] : []))
    }

    @Test func aSubagentsToolDoesNotClearTheMainAgentsRequest() throws {
        try send("claude/permission-request")
        try waitForNotification()
        try send("claude/helper-tool-finished", ["tool_name": "Read"])
        try send("claude/helper-tool-finished")
        #expect(try note.titles() == ["Run “touch made.txt”?"])
        try send("claude/tool-failed")
        #expect(try note.titles().isEmpty)
    }

    @Test func theMainAgentsToolDoesNotClearASubagentsRequest() throws {
        try send("claude/helper-permission-request")
        try waitForNotification()
        try send("claude/tool-failed", ["tool_name": "Read"])
        try send("claude/tool-failed")
        #expect(try note.titles() == ["Run “touch made-by-helper.txt”?"])
        try send("claude/helper-tool-finished")
        #expect(try note.titles().isEmpty)
    }

    @Test func aSubagentsRequestAfterStopWaitsThroughYourMessage() throws {
        try send("claude/prompt")
        try send("claude/stop-while-helper-runs")
        try send("claude/helper-permission-request")
        try waitForNotification()
        try send("claude/prompt")
        #expect(try note.titles() == ["Run “touch made-by-helper.txt”?"])
        try send("claude/helper-tool-finished")
        #expect(try note.titles().isEmpty)
    }

    @Test func aQuestionStaysWhenASubagentReportsBack() throws {
        try send("claude/prompt")
        try note.addFromTool(.question, "Deploy now?", to: chat)
        try send("claude/helper-reported")
        #expect(try note.titles() == ["Deploy now?"])
        #expect(try note.store.visibleItems().first?.chatName == "Blue test chat")
    }

    @Test func aPausedTurnAddsOneReviewAtItsEnd() throws {
        try send("claude/prompt")
        note.wait(90)
        try send("claude/stop-while-helper-runs")
        #expect(try note.titles().isEmpty)
        note.wait(90)
        try send("claude/helper-reported")
        note.wait(5)
        try send("claude/stop")
        #expect(try note.titles() == ["Finished working"])
    }

    @Test(arguments: [("subagent", "running", 0), ("workflow", "running", 0),
                      ("shell", "running", 1), ("subagent", "completed", 1)])
    func onlyARunningSubagentOrWorkflowPausesATurn(type: String, status: String, reviews: Int) throws {
        try send("claude/prompt")
        note.wait(300)
        try send("claude/stop", ["background_tasks": [["type": type, "status": status]]])
        #expect(try note.titles().count == reviews)
    }

    @Test(arguments: ["<task-notification>\nx", "  \n<agent-message from=\"a\">hi", "<cross-session-message>hi",
                      "Another Claude session sent a message: hi"])
    func automaticPromptsLeaveTheNoteAlone(prompt: String) throws {
        try send("claude/prompt")
        try note.addFromTool(.question, "Deploy now?", to: chat)
        try send("claude/prompt", ["prompt": prompt, "session_title": "Other"])
        #expect(try note.titles() == ["Deploy now?"])
        #expect(try note.store.visibleItems().first?.chatName == "Blue test chat")
    }

    @Test func aQuestionDialogShowsTheQuestion() throws {
        try send("claude/question-dialog")
        try waitForNotification()
        let item = try #require(try note.store.visibleItems().first)
        #expect(item.title == "Which color do you prefer?")
        #expect(item.question == "Which color do you prefer?")
        #expect(item.toolName == "AskUserQuestion")
    }

    @Test(arguments: [("AskUserQuestion", "Answer a question"), ("ExitPlanMode", "Review the plan")])
    func claudesOwnDialogsSayWhatIsAsked(tool: String, title: String) throws {
        try send("claude/question-dialog", ["tool_name": tool, "tool_input": [String: Any]()])
        try waitForNotification()
        #expect(try note.titles() == [title])
    }

    @Test func anItemAddedWhileContinuingIsAttachedAndAUserPromptClearsOnlyIt() throws {
        try note.addFromTool(.question, "Send it?", to: chat)
        let continuing = try #require(try note.store.visibleItems().first?.id)
        try note.store.move(continuing, from: .open, to: .continuing)
        let added = try note.store.add(Draft(kind: .review, title: "Probe"), agent: .claude, folder: "/elsewhere")

        try send("claude/item-added", ["tool_response": [["type": "text", "text": HookHandler.receipt(for: added)]]])
        try send("claude/prompt")
        try send("claude/permission-request")
        try waitForNotification()

        // The user's own prompt takes back the open review, so only the running question is still shown.
        let items = try note.store.visibleItems()
        #expect(items.map(\.id) == [continuing])
        #expect(items.map(\.state) == [.continuing])
        #expect(items.map(\.chatID) == [chat.id])
        #expect(items.map(\.chatName) == [nil])
        let review = try #require(try note.store.items(folder: chat.folder).first { $0.id == added })
        #expect(review.id == added)
        #expect(review.state == .cleared)
        #expect(review.chatID == chat.id)
    }

    @Test(arguments: ["mcp__sticky-notes__list_items", "mcp__other__add_item"])
    func onlyAddItemAttachesAnItem(tool: String) throws {
        let id = try note.store.add(Draft(kind: .review, title: "Probe"), agent: .claude, folder: "/w")
        try send("claude/item-added", [
            "tool_name": tool, "tool_response": [["type": "text", "text": HookHandler.receipt(for: id)]],
        ])
        #expect(try note.store.visibleItems().first?.chatID == nil)
    }

    @Test func theChatsNameComesFromTheSessionTitle() throws {
        try send("claude/prompt")
        try note.addFromTool(.review, "Check", to: chat)
        #expect(try note.store.visibleItems().first?.chatName == "Blue test chat")
    }

    @Test func codexUsesTheFallbackName() throws {
        try send("codex/prompt", ["session_title": "Not for Codex"])
        let id = try note.store.add(Draft(kind: .review, title: "Probe"), agent: .codex, folder: "/w")
        try send("codex/item-added", ["tool_response": [["type": "text", "text": HookHandler.receipt(for: id)]]])
        #expect(try note.store.visibleItems().first?.chatName == "project: Add the probe item.")
    }

    @Test func anEventWithoutAFolderKeepsTheKnownOne() throws {
        try send("claude/prompt")
        let id = try note.store.add(Draft(kind: .todo, title: "Probe"), agent: .claude, folder: "/w/site")
        try send("claude/item-added",
                 ["tool_response": [["type": "text", "text": HookHandler.receipt(for: id)]]], without: ["cwd"])
        #expect(try note.store.items(folder: "/w/site").map(\.chatID) == [chat.id])

        note.wait(300)
        try send("claude/stop", without: ["cwd"])
        #expect(try note.store.items(folder: "/Users/me/project").map(\.kind) == [.review])
        #expect(try note.store.db.run("SELECT folder FROM chats").first?["folder"]?.string == "/Users/me/project")
    }

    @Test(arguments: [("\n  \n\u{200B}\n\u{202E}Fixed it.\nMore.", "Fixed it"), ("\n\u{200B}\n", "Finished working")])
    func theReviewTitleIsTheFirstLineWithText(message: String, title: String) throws {
        try send("claude/prompt")
        note.wait(300)
        try send("claude/stop", ["last_assistant_message": message])
        #expect(try note.titles() == [title])
    }

    /// What is still open, shown or not.
    func open() throws -> [String] {
        try note.store.items(folder: "/Users/me/project", state: .open).map(\.title)
    }

    @Test func aDeniedRequestThatClaudeCarriesOnFromClearsAtStop() throws {
        try send("claude/prompt")
        try send("claude/permission-request")
        try waitForNotification()
        #expect(try note.titles() == ["Run “touch made.txt”?"])
        try send("claude/stop")
        #expect(try open().isEmpty)
    }

    @Test func stopClearsASubagentsRequestToo() throws {
        try send("claude/helper-permission-request")
        try waitForNotification()
        try send("claude/stop")
        #expect(try open().isEmpty)
    }

    @Test func aPausedStopClearsOnlyTheMainAgentsRequest() throws {
        try send("claude/permission-request", ["tool_name": "Read"])
        try send("claude/helper-permission-request")
        try send("claude/stop-while-helper-runs")
        #expect(try open() == ["Run “touch made-by-helper.txt”?"])
    }

    @Test func yourPromptClearsTheMainAgentsRequest() throws {
        try send("claude/permission-request")
        try waitForNotification()
        try send("claude/prompt")
        #expect(try open().isEmpty)
    }

    @Test(arguments: ["claude/permission-denied", "claude/stopped-by-user"])
    func interruptClearsASubagentsRequestToo(interrupt: String) throws {
        try send("claude/helper-permission-request")
        try waitForNotification()
        try send(interrupt)
        #expect(try open().isEmpty)
    }

    @Test func codexHasNoAutomaticPrompts() throws {
        let session = try #require(try load("codex/prompt")["session_id"] as? String)
        let codex = try #require(Chat(agent: .codex, id: session, folder: "/Users/me/project"))
        try note.addFromTool(.question, "Deploy now?", to: codex)
        try send("codex/prompt", ["prompt": "<task-notification>\nWhat is this?"])
        #expect(try note.titles().isEmpty)
    }

    @Test func aPromptWithoutAFolderKeepsTheChatsFolder() throws {
        try send("claude/prompt")
        try send("claude/prompt", without: ["cwd"])
        #expect(try note.store.db.run("SELECT folder FROM chats").first?["folder"]?.string == "/Users/me/project")
    }

}
