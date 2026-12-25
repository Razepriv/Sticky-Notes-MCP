import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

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

    /// The note swings when something lands on it or leaves it.
    @Test func tellsWhenItemsComeAndGo() throws {
        let app = try App()
        var felt: [String] = []
        app.model.onArrival = { felt.append("came") }
        app.model.onDeparture = { felt.append("went") }
        let approved = try app.add(.review, "Check it")
        #expect(app.model.isGrowing)
        _ = try app.add(.todo, "Renew the domain", chat: codexChat)
        app.model.approve(approved)
        app.wait(5)
        #expect(felt == ["came", "came", "went"])
        #expect(!app.model.isGrowing)
        app.model.refresh()
        #expect(felt.count == 3)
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

    @Test func replyingInTheChatDuringTheUndoTimeWins() async throws {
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
        // Real time, so that a run started by mistake has a chance to show itself.
        try await Task.sleep(for: .milliseconds(300))
        #expect(app.text("args") == nil)
    }

    @Test func aReviewCoveredByARequestStillClosesOnTime() throws {
        let app = try App()
        let item = try app.add(.review, "Check it")
        // Claude reveals a request once it is 5 seconds old. The request covers the review from then on.
        try app.hook("PermissionRequest", ["tool_name": "Bash"])
        app.time += 1
        app.model.approve(item)
        app.time += 4
        try app.hook("Notification", ["notification_type": "permission_prompt", "message": "Allow Bash?"])
        app.model.refresh()
        #expect(app.model.items.map(\.kind) == [.permission])
        app.wait(1)
        #expect(try app.state(item) == .approved)
        #expect(app.model.approvals.isEmpty)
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
