import Foundation
import Testing
@testable import TodoCore

/// Continuing an agent after the user approves its question.
struct RunTests {
    private func continuing(_ note: Note) throws -> String {
        try note.addFromTool(.question, "Send it?", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        #expect(try note.store.startRun(id))
        return id
    }

    @Test func anItemThatChangedInTheMeantimeIsNotMoved() throws {
        let note = try Note()
        try note.addFromTool(.question, "Send it?", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        try note.hook("UserPromptSubmit", ["prompt": "No, wait"])
        #expect(try !note.store.startRun(id))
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

    @Test func aFailedRunStaysClosedWhenTheChatMovedPastItAndTheNewerItemIsClosed() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.addFromTool(.question, "Which address?", to: chatA)
        try note.hook("UserPromptSubmit", ["prompt": "No, don't"])
        try note.store.failRun(id, marker: "Couldn't continue")
        #expect(try state(of: id, note) == .cleared)
        #expect(try note.titles().isEmpty)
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

    @Test func aReviewAddedDuringTheRunAndClosedSinceLeavesNoSecondReview() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.addFromTool(.review, "Check the sent mail", to: chatA)
        let review = try #require(try note.store.visibleItems().first { $0.kind == .review }?.id)
        try note.store.move(review, from: .open, to: .approved)
        try note.store.finishRun(id, reply: "Sent.")
        #expect(try note.titles().isEmpty)
    }

    @Test func aTodoAddedDuringTheRunDoesNotStopTheReview() throws {
        let note = try Note()
        let id = try continuing(note)
        try note.addFromTool(.todo, "Buy milk", to: chatA)
        try note.store.finishRun(id, reply: "Sent.")
        #expect(Set(try note.titles()) == ["Buy milk", "Sent."])
    }

    @Test func aSecondQuestionInTheSameChatWaitsForTheFirstRun() throws {
        let note = try Note()
        let first = try continuing(note)
        try note.addFromTool(.question, "Which address?", to: chatA)
        let second = try #require(try note.store.visibleItems().first { $0.title == "Which address?" }?.id)
        #expect(try !note.store.startRun(second))
        // Approved meanwhile, so it is crossed off until the first run is done.
        try note.store.move(second, from: .open, to: .approved)
        try note.store.finishRun(first, reply: "Sent.")
        try note.store.move(second, from: .approved, to: .open)
        #expect(try note.store.startRun(second))
    }

    @Test func aQuestionInAnotherChatCanStartMeanwhile() throws {
        let note = try Note()
        _ = try continuing(note)
        try note.addFromTool(.question, "Other chat?", to: chatB)
        let other = try #require(try note.store.visibleItems().first { $0.title == "Other chat?" }?.id)
        #expect(try note.store.startRun(other))
    }

    @Test func anOpenReviewWithAChatCannotStart() throws {
        let note = try Note()
        try note.addFromTool(.review, "Check the page", to: chatA)
        let id = try #require(try note.store.visibleItems().first?.id)
        #expect(try !note.store.startRun(id))
        #expect(try note.store.visibleItems().first?.state == .open)
    }

    @Test func anItemWithoutAChatCannotStart() throws {
        let note = try Note()
        let id = try note.store.add(Draft(kind: .question, title: "Loose", question: "OK?"), agent: .claude, folder: "/work")
        #expect(try !note.store.startRun(id))
        #expect(try note.store.visibleItems().first?.state == .open)
    }

    /// The running question, and a second one the agent asked meanwhile, which the user has approved.
    private func runningWithAWaitingQuestion(_ note: Note) throws -> (running: String, waiting: String) {
        let running = try continuing(note)
        try note.addFromTool(.question, "Which address?", to: chatA)
        let waiting = try #require(try note.store.visibleItems().first { $0.title == "Which address?" }?.id)
        return (running, waiting)
    }

    private func state(of id: String, _ note: Note) throws -> ItemState? {
        try note.store.items(folder: chatA.folder).first { $0.id == id }?.state
    }

    @Test func aReplyDuringARunClearsTheWaitingQuestionAndNotTheRunningOne() throws {
        let note = try Note()
        let (running, waiting) = try runningWithAWaitingQuestion(note)
        try note.hook("UserPromptSubmit", ["prompt": "No, don't"])
        #expect(try state(of: waiting, note) == .cleared)
        #expect(try state(of: running, note) == .continuing)
    }

    @Test func anAutomaticPromptDuringARunClearsNothing() throws {
        let note = try Note()
        let (running, waiting) = try runningWithAWaitingQuestion(note)
        try note.hook("UserPromptSubmit", ["prompt": "<task-notification>done</task-notification>"])
        #expect(try state(of: waiting, note) == .open)
        #expect(try state(of: running, note) == .continuing)
    }
}
