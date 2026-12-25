import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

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

    @Test func theArrowAppearsForEachKindOfExtraDetail() throws {
        let app = try App()
        _ = try app.store.add(Draft(kind: .todo, title: "Details", details: "More"), agent: .claude, folder: "/private/tmp")
        _ = try app.store.add(Draft(kind: .todo, title: "Prompt", prompt: "Do it"), agent: .claude, folder: "/private/tmp")
        _ = try app.add(.question, "Question", question: "OK?", chat: codexChat)
        try app.hook("PermissionRequest", ["tool_name": "Bash"])
        app.wait(6)
        try app.hook("Notification", ["notification_type": "permission_prompt"])
        app.wait(1)
        let items = app.model.items
        #expect(items.first { $0.title == "Details" }?.hasMore == true)
        #expect(items.first { $0.title == "Prompt" }?.hasMore == true)
        #expect(items.first { $0.title == "Question" }?.hasMore == true)
        #expect(items.first { $0.kind == .permission }?.hasMore == true)
    }

    @Test func theRowLabelOfAToDoSaysWhatItIsAndWhetherItIsApproved() throws {
        let app = try App()
        let item = try app.add(.todo, "Buy milk", chat: nil)
        #expect(app.model.rowLabel(item) == "Buy milk. tmp. Claude, to do")
        #expect(app.model.boxLabel(item) == "Approve Buy milk")
        app.model.approve(item)
        #expect(app.model.rowLabel(item) == "Approved. Buy milk. tmp. Claude, to do")
        #expect(app.model.boxLabel(item) == "Undo approving Buy milk")
        app.model.undo(item)
        #expect(app.model.rowLabel(item) == "Buy milk. tmp. Claude, to do")
        #expect(app.model.boxLabel(item) == "Approve Buy milk")
    }

    @Test func theRowLabelOfAQuestionLeavesItsTextOutWhileTheToggleIsOff() throws {
        let app = try App()
        let item = try app.add(.question, "Send it", question: "Shall I send it?")
        #expect(app.model.rowLabel(item) == "Send it. tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Approve Send it")
        app.model.approve(item)
        #expect(app.model.rowLabel(item) == "Approved. Send it. tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Undo approving Send it")
        app.model.undo(item)
        #expect(app.model.rowLabel(item) == "Send it. tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Approve Send it")
    }

    @Test func theRowLabelOfAQuestionReadsItsTextWhileTheToggleIsOn() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        let item = try app.add(.question, "Send it", question: "Shall I send it?")
        #expect(app.model.rowLabel(item) == "Send it. Shall I send it? tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Approve Send it, and tell Claude to go ahead")
        app.model.approve(item)
        #expect(app.model.rowLabel(item) == "Approved. Send it. Shall I send it? tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Undo approving Send it")
        app.model.undo(item)
        #expect(app.model.rowLabel(item) == "Send it. Shall I send it? tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Approve Send it, and tell Claude to go ahead")
    }

    @Test func aRowSaysForWhomAndFromWhere() throws {
        let app = try App()
        let id = try app.store.add(Draft(kind: .todo, title: "Send the offer", whom: " Dana at\nAcme "), agent: .claude, folder: "/Users/me/site")
        app.model.refresh()
        let item = try #require(app.model.items.first { $0.id == id })
        #expect(item.whom == "Dana at Acme")
        #expect(item.place == "site")
        #expect(app.model.rowLabel(item) == "Send the offer. For Dana at Acme. site. Claude, to do")
        // A chat named after its folder does not say the folder twice, and one with its own name says both.
        try app.hook("UserPromptSubmit", ["prompt": "Fix the login"])
        #expect(try app.add(.review, "One").place == "tmp: Fix the login")
        try app.hook("UserPromptSubmit", ["prompt": "Go on", "session_title": "Landing page"])
        #expect(try app.add(.review, "Two").place == "tmp: Landing page")
    }

    @Test func aQuestionThatIsTheTitleIsNotReadTwice() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        let item = try app.add(.question, "Send it", question: "Send it")
        #expect(app.model.rowLabel(item) == "Send it. tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Approve Send it, and tell Claude to go ahead")
        app.model.approve(item)
        #expect(app.model.rowLabel(item) == "Approved. Send it. tmp. Claude, needs your yes")
        #expect(app.model.boxLabel(item) == "Undo approving Send it")
        app.model.undo(item)
        #expect(app.model.rowLabel(item) == "Send it. tmp. Claude, needs your yes")
    }

    @Test func aQuestionWithoutAnEndingStopGetsOneBeforeItsOrigin() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        let plain = try app.add(.question, "Send it", question: "Shall I send it")
        #expect(app.model.rowLabel(plain) == "Send it. Shall I send it. tmp. Claude, needs your yes")
        let ended = try app.add(.question, "Wait", question: "Still waiting…")
        #expect(app.model.rowLabel(ended) == "Wait. Still waiting… tmp. Claude, needs your yes")
    }

    @Test func aQuestionThatOnlyDiffersInItsSpacesIsNotReadTwice() throws {
        let app = try App()
        app.settings.continuesAfterApprove = true
        let item = try app.add(.question, "Send it", question: "Send it ")
        #expect(app.model.rowLabel(item) == "Send it. tmp. Claude, needs your yes")
        #expect(item.extraQuestion == nil)
    }
}
