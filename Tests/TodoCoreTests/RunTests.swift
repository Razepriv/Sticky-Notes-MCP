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
