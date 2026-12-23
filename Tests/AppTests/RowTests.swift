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
