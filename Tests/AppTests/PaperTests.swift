import AppKit
import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

/// How the paper moves. Lengths are in points, and y points down.
@MainActor
struct PaperTests {
    private let size = CGSize(width: 252, height: 300)
    private let rest = CGSize(width: 34, height: 29)

    @Test func aSpringEndsExactlyAtItsTarget() {
        var spring = Spring(0, response: 0.3, damping: 0.6)
        spring.target = 100
        for _ in 0..<240 { spring.step(1.0 / 60) }
        #expect(spring.isAtRest)
        #expect(spring.value == 100)
    }

    @Test func aSpringKeepsItsSpeedWhenItsTargetChanges() {
        var spring = Spring(0)
        spring.target = 100
        for _ in 0..<6 { spring.step(1.0 / 60) }
        let speed = spring.velocity
        spring.target = 0
        #expect(speed > 0)
        #expect(spring.velocity == speed)
    }

    @Test func aSpringSurvivesALongPause() {
        var spring = Spring(0, response: 0.3, damping: 0.3)
        spring.target = 100
        for _ in 0..<60 { spring.step(5) }
        #expect(abs(spring.value - 100) < 1)
    }

    @Test func aClickOnTheCornerTurnsThePage() {
        var peel = Peel(size: size, rest: rest)
        peel.letGo(.zero, velocity: .zero)
        #expect(peel.end == .turned)
        for _ in 0..<240 where !peel.isOver { peel.step(1.0 / 60) }
        #expect(peel.isOver)
    }

    @Test func aCornerPulledALittleFallsBack() {
        var peel = Peel(size: size, rest: rest)
        peel.pull(CGSize(width: -40, height: -30))
        #expect(peel.x.value == 74)
        #expect(peel.y.value == 59)
        peel.letGo(CGSize(width: -40, height: -30), velocity: .zero)
        #expect(peel.end == .fellBack)
        for _ in 0..<240 where !peel.isOver { peel.step(1.0 / 60) }
        #expect(peel.isOver)
        #expect(peel.x.value == 34)
        #expect(peel.opacity == 1)
    }

    @Test func aFlickTurnsThePageAndTheOtherWayPutsItBack() {
        var thrown = Peel(size: size, rest: rest)
        thrown.pull(CGSize(width: -40, height: -30))
        thrown.letGo(CGSize(width: -40, height: -30), velocity: CGSize(width: -1_500, height: -1_500))
        #expect(thrown.end == .turned)
        var returned = Peel(size: size, rest: rest)
        returned.pull(CGSize(width: -220, height: -260))
        returned.letGo(CGSize(width: -220, height: -260), velocity: CGSize(width: 2_000, height: 2_000))
        #expect(returned.end == .fellBack)
    }

    @Test func aSheetThatFallsBackSpringsUpOnce() {
        var peel = Peel(size: size, rest: rest)
        peel.pull(CGSize(width: -90, height: -60))
        peel.letGo(CGSize(width: -90, height: -60), velocity: .zero)
        #expect(peel.end == .fellBack)
        var lowest = peel.x.value
        for _ in 0..<240 where !peel.isOver { peel.step(1.0 / 60); lowest = min(lowest, peel.x.value) }
        #expect(lowest < 34 && lowest > 0)
        #expect(peel.isOver)
    }

    @Test func aFastSheetBendsWider() {
        func widest(_ speed: Double) -> Double {
            var peel = Peel(size: size, rest: rest), widest = 0.0
            peel.pull(CGSize(width: -40, height: -30))
            peel.letGo(CGSize(width: -40, height: -30), velocity: CGSize(width: -speed, height: -speed))
            for _ in 0..<240 where !peel.isOver { peel.step(1.0 / 60); widest = max(widest, peel.bend.value) }
            return widest
        }
        #expect(widest(2_500) > widest(500))
    }

    /// Whatever happens to the note, and however often, it stays inside its window.
    @Test(arguments: [60.0, 150, 300, 640]) func theNoteNeverSwingsOutOfItsWindow(length: Double) {
        var note = Pendulum()
        note.length = length
        let nudges: [Pendulum.Nudge] = [.landed, .landed, .turned, .lightened, .turned, .landed]
        var most = 0.0
        for frame in 0..<900 {
            if frame < 600, frame.isMultiple(of: 7) { note.knock(nudges[frame / 7 % nudges.count]) }
            note.step(1.0 / 60)
            most = max(most, abs(note.angle.value))
        }
        #expect(most > note.widest * 0.25)
        #expect(most <= note.widest * 1.02)
        #expect(note.angle.isAtRest)
    }

    @Test func aLongerNoteSwingsSlowerAndLess() {
        func swing(_ length: Double) -> (widest: Double, time: Int) {
            var note = Pendulum(), widest = 0.0, frame = 0
            note.length = length
            note.knock(.landed)
            repeat { note.step(1.0 / 60); widest = max(widest, note.angle.value); frame += 1 } while note.angle.value > 0
            return (widest, frame)
        }
        let short = swing(120), long = swing(480)
        #expect(long.widest < short.widest)
        #expect(long.time > short.time)
    }

    @Test func aSheetThatWasLetGoCannotBePulled() {
        var peel = Peel(size: size, rest: rest)
        peel.letGo(.zero, velocity: .zero)
        let before = peel.x.value
        peel.pull(CGSize(width: -200, height: 0))
        #expect(peel.x.value == before)
    }

    @Test(arguments: [-1.0, 0, 1])
    func aTossedLineBouncesAboveTheFloorAndIsGoneSoon(push: Double) {
        var toss = Toss(strip: CGRect(x: 200, y: 110, width: 252, height: 60), view: CGSize(width: 660, height: 1_200), push: push, seed: 3)
        #expect(toss.ball.crumple == 0)
        var lowest: Float = 0
        while !toss.isOver, toss.time < 10 {
            toss.step(1.0 / 60)
            lowest = max(lowest, toss.ball.center.y + toss.ball.radius)
        }
        #expect(toss.isOver)
        #expect(toss.time < 4.1)
        #expect(toss.bounces >= 3)
        #expect(toss.ball.crumple == 1)
        #expect(lowest <= 1_200.01)
        #expect(toss.ball.center.x > 0 && toss.ball.center.x < 660)
    }

    @Test func theWindowIsBiggerThanThePaperByItsMargins() {
        let frame = NoteWindow.windowFrame(paper: CGRect(x: 100, y: 200, width: 252, height: 300))
        #expect(frame == CGRect(x: 76, y: 170, width: 300, height: 410))
    }

    /// The shader is only compiled when the app starts, so a mistake in it would not stop the build.
    @Test(.enabled(if: PaperRenderer.canDraw)) func paperPinAndBallAreDrawn() throws {
        let renderer = try #require(PaperRenderer.shared)
        var sheet = Sheet(Look())
        sheet.view = SIMD2(100, 100)
        sheet.origin = SIMD2(10, 10)
        sheet.size = SIMD2(80, 80)
        sheet.hasPin = 1
        sheet.scale = 1
        let paper = try pixels(try #require(renderer.picture(of: sheet)))
        #expect(paper(20, 60).allSatisfy { $0 > 0 } && paper(20, 60)[3] == 255)
        #expect(paper(20, 60)[2] < paper(20, 60)[0])
        #expect(paper(50, 24)[0] > 120 && paper(50, 24)[1] < 110)
        #expect(paper(1, 1)[3] < 60)
        sheet.tip = SIMD2(40, 40)
        let folded = try pixels(try #require(renderer.picture(of: sheet)))
        #expect(folded(60, 60) != paper(60, 60))

        var ball = Ball(Look())
        ball.view = SIMD2(100, 100)
        ball.center = SIMD2(50, 50)
        ball.size = SIMD2(90, 40)
        ball.crumple = 1
        let crumpled = try pixels(try #require(renderer.picture(of: ball, scale: 1)))
        #expect(crumpled(50, 50)[3] == 255)
        #expect(crumpled(10, 50)[3] == 0)
    }

    /// macOS sends a click anywhere in a Metal view to its window, so none may lie over the empty part above the paper.
    @Test func clicksAboveThePaperReachTheWindowBehind() {
        let stage = PaperStage(words: NSView(), look: Look())
        stage.creature.scene = { Performer.Scene(home: PaperStage.seat) }
        stage.setFrameSize(CGSize(width: 300, height: 410))
        let drawings = stage.subviews.filter { $0 is MetalView }
        #expect(drawings.count == 2)
        for x in [10.0, 60, 110, 150] {
            #expect(!drawings.contains { $0.frame.contains(CGPoint(x: x, y: 410 - 40)) })
        }
    }

    /// The strip lies flat over everything at first, and must not cover the creature that tears it off.
    @Test(.enabled(if: PaperRenderer.canDraw)) func theCreatureStandsInFrontOfWhatItHolds() throws {
        let renderer = try #require(PaperRenderer.shared)
        var ball = Ball(Look())
        ball.view = SIMD2(200, 200)
        ball.center = SIMD2(100, 100)
        ball.size = SIMD2(180, 180)
        let size = CGSize(width: 112, height: 176)
        let creature = Performer(home: .zero).plush(Look(), view: size, feet: CGPoint(x: 56, y: 108), scale: 1)
        let alone = try pixels(try #require(renderer.picture(of: creature)))
        let strip = try pixels(try #require(renderer.picture(of: ball, scale: 1)))
        let both = try pixels(try #require(renderer.picture(of: ball, holder: (creature, CGPoint(x: 40, y: 10)), scale: 1)))
        #expect(alone(56, 96)[3] == 255)
        #expect(both(96, 106) == alone(56, 96))
        #expect(strip(96, 106) != alone(56, 96))
        // Around it the strip is as it was.
        #expect(both(20, 150) == strip(20, 150))
        #expect(both(100, 30) == strip(100, 30))
    }

    /// Red, green, blue, and opacity at a place in a picture.
    private func pixels(_ picture: CGImage) throws -> (Int, Int) -> [UInt8] {
        let data = try #require(picture.dataProvider?.data) as Data
        return { x, y in
            let start = y * picture.bytesPerRow + x * 4
            return [data[start + 2], data[start + 1], data[start], data[start + 3]]
        }
    }
}

@MainActor
struct StarTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func aMonthStartsOnTheRightWeekday() throws {
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        let month = StarMonth(date, calendar: calendar)
        #expect(month.name == "December")
        #expect(month.days.count == 31)
        #expect(month.days.first == "2026-12-01")
        #expect(month.today == "2026-12-24")
        // 1 December 2026 is a Tuesday. In Britain the week starts on Monday, in the United States on Sunday.
        #expect(month.offset == 1)
        var american = calendar
        american.firstWeekday = 1
        #expect(StarMonth(date, calendar: american).offset == 2)
    }

    @Test func clearingTheNoteEarnsOneStarADay() throws {
        let app = try App()
        #expect(!app.model.hasStarToday)
        for title in ["One", "Two"] {
            app.model.approve(try app.add(.todo, title))
            #expect(app.settings.starDays.count == (title == "One" ? 0 : 1))
            app.wait(6)
            #expect(app.model.items.isEmpty)
            #expect(app.settings.starDays == [StarMonth.key(app.time)])
        }
        app.wait(24 * 3_600)
        #expect(!app.model.hasStarToday)
        app.model.approve(try app.add(.todo, "Three"))
        app.wait(6)
        #expect(app.settings.starDays.count == 2)
    }

    @Test func noStarWhileSomethingIsWaiting() throws {
        let app = try App()
        let first = try app.add(.todo, "One")
        _ = try app.add(.todo, "Two")
        app.model.approve(first)
        app.wait(6)
        #expect(app.model.items.count == 1)
        #expect(app.settings.starDays.isEmpty)
    }

    @Test func answeringInTheChatCountsToo() throws {
        let app = try App()
        _ = try app.add(.question, "Q", question: "OK?")
        try app.hook("UserPromptSubmit", ["prompt": "Yes"])
        app.wait(1)
        #expect(app.model.hasStarToday)
    }

    @Test func aNoteThatWasAlreadyEmptyEarnsNothing() throws {
        let app = try App()
        app.wait(1)
        let next = app.newModel()
        next.start()
        #expect(app.settings.starDays.isEmpty)
    }

    @Test func losingTheNoteToADamagedFileEarnsNothing() throws {
        let app = try App()
        _ = try app.add(.review, "Lost")
        // Overwritten in place, so that the open note meets the damage too.
        for ending in ["", "-shm"] {
            let file = try FileHandle(forWritingTo: app.folder.appending(path: "items.sqlite\(ending)"))
            try file.write(contentsOf: Data(repeating: 0x5A, count: 8_192))
            try file.close()
        }
        // Without its journal, SQLite cannot put the note back together.
        let journal = try FileHandle(forWritingTo: app.folder.appending(path: "items.sqlite-wal"))
        try journal.truncate(atOffset: 0)
        try journal.close()
        for _ in 0..<3 { app.wait(1) }
        #expect(app.model.items.isEmpty)
        #expect(app.model.notice?.contains("damaged") == true)
        #expect(app.settings.starDays.isEmpty)
    }

    @Test func quittingRightAfterTheLastApprovalStillEarnsTheStar() async throws {
        let app = try App()
        app.model.approve(try app.add(.todo, "One"))
        await app.model.quit()
        #expect(app.model.hasStarToday)
    }

    @Test func onlyAnApprovedItemIsTornOff() throws {
        let app = try App()
        var torn: [String] = []
        app.model.onApproved = { torn.append($0.title); return false }
        app.model.approve(try app.add(.todo, "Approved"))
        let undone = try app.add(.todo, "Undone")
        app.model.approve(undone)
        app.model.undo(undone)
        _ = try app.add(.review, "Answered")
        try app.hook("UserPromptSubmit", ["prompt": "Thanks"])
        app.wait(6)
        #expect(torn == ["Approved"])
    }

    @Test func starsAreRememberedForAYear() throws {
        let app = try App()
        app.settings.starDays = (0..<366).map { "old \($0)" }
        app.model.approve(try app.add(.todo, "One"))
        app.wait(6)
        #expect(app.settings.starDays.count == 366)
        #expect(app.settings.starDays.first == "old 1")
        #expect(app.model.hasStarToday)
    }
}
