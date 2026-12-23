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
