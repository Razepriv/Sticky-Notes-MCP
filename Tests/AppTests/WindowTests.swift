import AppKit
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

    @Test func remembersTheUsersChoices() throws {
        let name = "sticky-notes-tests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let defaults = try #require(UserDefaults(suiteName: name))
        let settings = Settings(defaults: defaults)
        #expect(settings.place == .onTop)
        #expect(!settings.continuesAfterApprove)
        #expect(settings.corner == nil)
        settings.place = .onDesktop
        settings.continuesAfterApprove = true
        settings.isRolledUp = true
        settings.corner = CGPoint(x: 12, y: 700)
        let next = Settings(defaults: defaults)
        #expect(next.place == .onDesktop)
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
