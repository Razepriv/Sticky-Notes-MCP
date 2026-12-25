import AppKit
import SwiftUI
import Testing
import TodoCore
@testable import StickyNotesMCP

/// Where the note goes. Screen coordinates start at the bottom left.
@MainActor
struct WindowTests {
    private let main = CGRect(x: 0, y: 0, width: 1_000, height: 800)
    private let second = CGRect(x: 1_000, y: 0, width: 1_000, height: 800)

    private func origin(_ corner: CGPoint?, height: CGFloat = 200) -> CGPoint {
        NoteWindow.origin(corner: corner, size: CGSize(width: 240, height: height), screens: [main, second])
    }

    @Test func startsAtTheTopRight() {
        #expect(origin(nil) == CGPoint(x: 740, y: 580))
    }

    @Test func returnsToWhereItWasLeft() {
        #expect(origin(CGPoint(x: 1_200, y: 700)) == CGPoint(x: 1_200, y: 500))
        #expect(origin(CGPoint(x: 1_200, y: 800)) == CGPoint(x: 1_200, y: 600))
    }

    @Test func comesBackWhenItsScreenIsGone() {
        #expect(origin(CGPoint(x: 5_000, y: 700)) == CGPoint(x: 740, y: 580))
    }

    @Test func staysOnTheScreen() {
        #expect(origin(CGPoint(x: 100, y: 150)) == CGPoint(x: 100, y: 0))
        #expect(origin(CGPoint(x: 1_900, y: 700)) == CGPoint(x: 1_760, y: 500))
        // Taller than the screen: the top bar is what has to stay in reach.
        #expect(origin(CGPoint(x: 100, y: 700), height: 900) == CGPoint(x: 100, y: -100))
    }

    @Test func aNoteDraggedOffTheLeftEdgeComesBackOntoItsScreen() {
        #expect(origin(CGPoint(x: -50, y: 700)) == CGPoint(x: 0, y: 500))
    }

    @Test func aNoteHangingBelowTheScreenComesBackOntoIt() {
        #expect(origin(CGPoint(x: 300, y: 50)) == CGPoint(x: 300, y: 0))
    }

    @Test func aNoteMostlyOnTheSecondScreenStaysThere() {
        #expect(origin(CGPoint(x: 950, y: 700)) == CGPoint(x: 1_000, y: 500))
    }

    /// The window is made but never shown, so nothing appears on the screen.
    @Test func theWindowGrowsAndShrinksWithTheNote() throws {
        let app = try App()
        let window = NoteWindow(model: app.model) { NSMenu() }
        func height() -> CGFloat {
            window.panel.layoutIfNeeded()
            return window.panel.frame.height
        }
        let empty = height()
        let items = try (1...4).map { try app.add(.todo, "Item \($0)") }
        let full = height()
        #expect(full > empty)
        app.settings.isRolledUp = true
        let rolled = height()
        #expect(rolled < empty)
        app.settings.isRolledUp = false
        #expect(height() == full)
        app.model.page = .stars
        #expect(height() != full)
        app.model.page = .list
        for item in items { try app.store.move(item.id, from: .open, to: .cleared) }
        app.model.refresh()
        #expect(height() < full)
        #expect(window.panel.frame.width == Style.width + Style.margins.leading + Style.margins.trailing)
    }

    /// The note is near the top of the screen more often than not, and the sheet turns over above it.
    @Test func aSceneAboveTheScreenStaysWhereItBelongs() throws {
        let screen = try #require(NSScreen.screens.first)
        let note = NotePanel()
        let frame = CGRect(x: screen.frame.minX + 40, y: screen.frame.maxY - 200, width: 300, height: 500)
        #expect(Overlay(frame: frame, above: note).constrainFrameRect(frame, to: screen) == frame)
    }

    /// January 2027 needs six weeks. The picture on the sheet that is turned over has to show all of them.
    @Test func thePictureOfAPageIsAsTallAsThePage() throws {
        let app = try App()
        _ = try app.add(.review, "Check the login fix")
        for page in [NoteModel.Page.list, .stars] {
            let live = NSHostingView(rootView: NotePage(model: app.model, page: page)).fittingSize
            let picture = try #require(ImageRenderer(content: NotePage(model: app.model, page: page, isPicture: true)).nsImage).size
            #expect(abs(live.height - picture.height) <= 1, "\(page): \(live.height) and \(picture.height)")
        }
    }

    @Test func aClickedNoteGoesBackOnceThePointerHasLeftIt() {
        var visit = NoteWindow.Visit(isCalled: false)
        func isDone(after time: Double, isOver: Bool, isBusy: Bool) -> Bool { visit.pass(time, isOver: isOver, isBusy: isBusy) }
        #expect(!isDone(after: 60, isOver: true, isBusy: false))
        #expect(!isDone(after: 2, isOver: false, isBusy: false))
        // Something is open, or can still be undone.
        #expect(!isDone(after: 60, isOver: false, isBusy: true))
        #expect(!isDone(after: 2, isOver: false, isBusy: false))
        #expect(isDone(after: 1, isOver: false, isBusy: false))
        #expect(visit.endsWithAnotherApp)
    }

    @Test func aCalledNoteWaitsForThePointer() {
        var visit = NoteWindow.Visit(isCalled: true)
        func isDone(after time: Double, isOver: Bool, isBusy: Bool) -> Bool { visit.pass(time, isOver: isOver, isBusy: isBusy) }
        #expect(!visit.endsWithAnotherApp)
        #expect(!isDone(after: 60, isOver: false, isBusy: false))
        #expect(visit.endsWithAnotherApp)
        #expect(!isDone(after: 1, isOver: true, isBusy: false))
        #expect(isDone(after: 3, isOver: false, isBusy: false))
    }

    @Test func remembersTheUsersChoices() throws {
        let name = "sticky-notes-tests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let defaults = try #require(UserDefaults(suiteName: name))
        let settings = Settings(defaults: defaults)
        #expect(settings.place == .onDesktop)
        #expect(!settings.continuesAfterApprove)
        #expect(settings.corner == nil)
        settings.place = .onTop
        settings.continuesAfterApprove = true
        settings.isRolledUp = true
        settings.corner = CGPoint(x: 12, y: 700)
        let next = Settings(defaults: defaults)
        #expect(next.place == .onTop)
        #expect(next.continuesAfterApprove)
        #expect(next.isRolledUp)
        #expect(next.corner == CGPoint(x: 12, y: 700))
    }

    @Test func aSecondCopyDoesNotGetTheLockOfANote() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-lock-\(UUID().uuidString)")
        let other = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-lock-\(UUID().uuidString)")
        defer { for dir in [folder, other] { try? FileManager.default.removeItem(at: dir) } }
        #expect(NoteLock.take(in: folder))
        #expect(!NoteLock.take(in: folder))
        #expect(NoteLock.take(in: other))
    }
}
