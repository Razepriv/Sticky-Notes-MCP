import CoreGraphics
import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

/// What the creature does, without a window.
@MainActor
struct PerformerTests {
    private let home = CGPoint(x: 230, y: 80)
    private let rows = ["a": CGRect(x: 38, y: 124, width: 224, height: 70), "b": CGRect(x: 38, y: 194, width: 224, height: 70)]

    private var scene: Performer.Scene {
        Performer.Scene(home: home, lines: { id in
            rows[id].map { [CGRect(x: 67, y: $0.minY + 6, width: 180, height: 21), CGRect(x: 67, y: $0.minY + 28, width: 90, height: 21)] }
        }, row: { rows[$0] })
    }

    /// Runs until it is still again. Returns what happened, and checks at each moment that nothing jumps.
    private func run(_ performer: inout Performer, _ scene: Performer.Scene, until end: Double = 20,
                     each: (Performer, [Performer.Event]) -> Void = { _, _ in }) -> [Performer.Event] {
        var events: [Performer.Event] = [], time = 0.0
        while time < end {
            let before = performer.position
            let now = performer.step(1.0 / 120, in: scene)
            events += now
            each(performer, now)
            #expect(hypot(performer.position.x - before.x, performer.position.y - before.y) < 32, "jumped at \(time)")
            time += 1.0 / 120
            if performer.isAtRest { break }
        }
        return events
    }

    private func notInk(_ events: [Performer.Event]) -> [Performer.Event] {
        events.filter { if case .ink = $0 { false } else { $0 != .landed } }
    }

    @Test func itCrossesOutATitleAndGoesHome() {
        var performer = Performer(home: home)
        performer.strike("a")
        var last = 0.0
        let events = run(&performer, scene) { _, now in
            for case .ink(_, let part) in now {
                #expect(part >= last)
                last = part
            }
        }
        #expect(notInk(events) == [.penDown, .struck("a")])
        #expect(last == 1)
        #expect(performer.isAtRest)
        #expect(performer.position == home)
    }

    @Test func itTearsALineOffHoldsItAndThrowsIt() {
        var performer = Performer(home: home)
        performer.toss("b")
        var torn: Double?, thrown: Double?, clock = 0.0
        let events = run(&performer, scene) { _, now in
            clock += 1.0 / 120
            if now.contains(.torn("b")) { torn = clock }
            if now.contains(.thrown("b")) { thrown = clock }
        }
        #expect(notInk(events) == [.torn("b"), .thrown("b")])
        // The line is a ball before it is thrown.
        #expect((thrown ?? 0) - (torn ?? 0) >= Toss.crumpling)
        #expect(performer.position == home)
    }

    /// However many boxes are ticked at once, one thing is finished before the next begins.
    @Test func jobsNeverOverlap() {
        var performer = Performer(home: home)
        performer.strike("a")
        performer.strike("b")
        performer.toss("a")
        performer.toss("b")
        performer.cheer()
        let events = notInk(run(&performer, scene))
        #expect(events == [.penDown, .struck("a"), .penDown, .struck("b"), .torn("a"), .thrown("a"), .torn("b"), .thrown("b"), .cheered])
        #expect(performer.isAtRest)
    }

    @Test func takingBackAnApprovalStopsThePen() {
        var performer = Performer(home: home)
        performer.strike("a")
        var isCancelled = false
        while !isCancelled {
            for case .ink(_, let part) in performer.step(1.0 / 120, in: scene) where part > 0.3 { isCancelled = true }
        }
        performer.cancel("a")
        let events = run(&performer, scene)
        #expect(notInk(events).isEmpty)
        #expect(events.count { $0 != .landed } == 0)
        #expect(performer.position == home)
    }

    /// It rests lying down, is on its feet before it leaves, and lies down again only at home.
    @Test func itLiesDownWhenItHasNothingToDo() {
        func lying(_ performer: Performer) -> Float {
            performer.plush(Look(), view: CGSize(width: 104, height: 176), feet: CGPoint(x: 52, y: 108), scale: 1).lie
        }
        var performer = Performer(home: home)
        #expect(lying(performer) == 1)
        performer.strike("a")
        performer.toss("a")
        var before: Float = 1, lowest: Float = 1
        _ = run(&performer, scene) { now, _ in
            let part = lying(now)
            #expect(abs(part - before) < 0.2, "it changed its pose in one moment")
            if now.position != home { #expect(part < 0.05) }
            before = part
            lowest = min(lowest, part)
        }
        #expect(lowest == 0)
        #expect(lying(performer) == 1)
    }

    /// Something new makes it look up, but work does not wait for that.
    @Test func itLooksUpWithoutGettingUp() {
        var performer = Performer(home: home)
        performer.notice()
        var highest: Float = 0
        _ = run(&performer, scene) { now, _ in
            #expect(now.isLying)
            highest = max(highest, now.plush(Look(), view: .zero, feet: .zero, scale: 1).perk)
        }
        #expect(highest > 0.9)
        performer.notice()
        _ = performer.step(1.0 / 120, in: scene)
        performer.strike("a")
        var time = 0.0
        while performer.isLying, time < 2 { _ = performer.step(1.0 / 120, in: scene); time += 1.0 / 120 }
        #expect(time < 0.4)
    }

    @Test func aRowThatIsGoneIsDoneAtOnce() {
        var performer = Performer(home: home)
        performer.strike("gone")
        performer.toss("gone")
        #expect(performer.step(1.0 / 120, in: scene) == [.ink("gone", 1), .struck("gone"), .torn("gone"), .thrown("gone")])
        #expect(performer.isIdle)
    }

    @Test func finishingEarlySettlesEveryJob() {
        var performer = Performer(home: home)
        performer.strike("a")
        performer.toss("b")
        for _ in 0..<30 { _ = performer.step(1.0 / 120, in: scene) }
        #expect(performer.finishAll() == [.ink("a", 1), .struck("a"), .torn("b"), .thrown("b")])
        #expect(notInk(run(&performer, scene)).isEmpty)
        #expect(performer.position == home)
    }

    /// The highest it gets has to fit in the margin above the paper, ears and hat included.
    @Test func itStaysInsideTheWindow() {
        var performer = Performer(home: home)
        performer.strike("a")
        performer.toss("a")
        performer.cheer()
        var highest = CGFloat.infinity
        _ = run(&performer, scene) { now, _ in highest = min(highest, now.position.y - now.height) }
        #expect(highest - 62 >= 0)
    }

    @Test func thePenCrossesOutEveryLineInTurn() {
        let lines = [CGRect(x: 0, y: 0, width: 192, height: 20), CGRect(x: 0, y: 22, width: 92, height: 20)]
        #expect(Performer.stroke(lines, at: 0) == (0, 0, 0, false))
        let end = Performer.stroke(lines, at: 5)
        #expect(end == (1, 100, 1, true))
        let between = Performer.stroke(lines, at: 200.0 / 560 + 0.05)
        #expect(abs(between.ink - 2.0 / 3) < 0.001)
    }

    @Test func aHeldBallWaitsAboveTheHeadUntilItIsThrown() {
        let hold = CGPoint(x: 368, y: 120)
        var toss = Toss(strip: CGRect(x: 204, y: 130, width: 252, height: 70), hold: hold, view: CGSize(width: 660, height: 900), push: 1, seed: 3)
        for _ in 0..<60 { toss.step(1.0 / 120) }
        #expect(toss.isHeld)
        #expect(toss.ball.center == SIMD2(368, 120))
        #expect(toss.ball.crumple == 1)
        #expect(toss.isBehindHolder)
        toss.letGo()
        toss.step(1.0 / 120)
        #expect(toss.isBehindHolder)
        while toss.isBehindHolder { toss.step(1.0 / 120) }
        // Its lowest point is above the tallest ears before it comes to the front.
        #expect(Double(toss.ball.center.y + toss.ball.radius) < 120 + Performer.hold.y - 76)
        var wentBehindAgain = false
        while !toss.isOver, toss.time < 10 {
            toss.step(1.0 / 120)
            if toss.isBehindHolder { wentBehindAgain = true }
        }
        #expect(toss.isOver)
        #expect(toss.bounces >= 3)
        #expect(!wentBehindAgain)
    }

    @Test func aBallNobodyThrowsFallsByItself() {
        var toss = Toss(strip: CGRect(x: 204, y: 130, width: 252, height: 70), hold: CGPoint(x: 368, y: 120),
                        view: CGSize(width: 660, height: 900), push: 0, seed: 3)
        while !toss.isOver, toss.time < 10 { toss.step(1.0 / 60) }
        #expect(toss.isOver)
    }
}

/// A row stays while the creature carries it off, but the approval is saved first.
@MainActor
struct LeavingTests {
    @Test func anApprovalIsSavedBeforeItsRowLeaves() throws {
        let app = try App()
        app.model.onApproved = { _ in true }
        let first = try app.add(.todo, "One"), second = try app.add(.todo, "Two")
        app.model.approve(first)
        app.wait(6)
        #expect(try app.state(first) == .approved)
        #expect(app.model.items.map(\.id) == [first.id, second.id])
        #expect(app.model.isCrossedOut(first))
        #expect(app.model.waitingCount == 1)
        // Its box and its dialog do nothing anymore.
        app.model.approve(first)
        app.model.undo(first)
        app.model.open(first)
        #expect(app.model.detailID == nil)
        #expect(app.model.approvals.isEmpty)
        app.model.tear(first.id)
        #expect(app.model.isTorn(first))
        app.model.release(first.id)
        #expect(app.model.items.map(\.id) == [second.id])
        #expect(app.model.ink.isEmpty)
    }

    @Test func aRowNobodyTakesAwayLeavesByItself() throws {
        let app = try App()
        app.model.onApproved = { _ in true }
        app.model.approve(try app.add(.todo, "One"))
        app.wait(6)
        #expect(app.model.items.count == 1)
        app.wait(NoteModel.longestLeaving)
        #expect(app.model.items.isEmpty)
    }

    @Test func undoTakesTheInkAwayAndTellsTheCreature() throws {
        let app = try App()
        var undone: [String] = []
        app.model.onTicked = { _ in true }
        app.model.onUndone = { undone.append($0.id) }
        let item = try app.add(.todo, "One")
        app.model.approve(item)
        #expect(app.model.ink[item.id] == 0)
        app.model.undo(item)
        #expect(app.model.ink[item.id] == nil)
        #expect(undone == [item.id])
    }

    @Test func onlyNewItemsAreAnnounced() throws {
        let app = try App()
        _ = try app.add(.todo, "Old")
        let next = app.newModel()
        var arrivals = 0
        next.onArrival = { arrivals += 1 }
        next.start()
        #expect(arrivals == 0)
        _ = try app.add(.todo, "New")
        next.refresh()
        next.refresh()
        #expect(arrivals == 1)
    }
}

@MainActor
struct LookTests {
    /// Whatever the user picks, the words on the paper can be read.
    @Test func everyPenCanBeReadOnEveryPaper() {
        for paper in Look.papers + [Tint(hex: 0x808080), .black, .white] {
            for pen in Look.pens + [paper, .white] {
                var look = Look()
                look.paper = paper
                look.pen = pen
                #expect(look.penTint.contrast(with: paper) >= 4.5)
                #expect(look.fadedTint.contrast(with: paper) >= 4.5)
                #expect(look.inkTint.contrast(with: paper) >= 5)
            }
        }
    }

    @Test func theOriginalLookIsYellowPaperAndABluePen() {
        let look = Look()
        #expect(look.penTint == look.pen)
        #expect(look.paper == Tint(hex: 0xFEED87))
        #expect(look.ruling == .plain)
    }

    @Test func aStyleChangesThePaperButNotTheCreature() {
        #expect(Preset.classic.applied(to: Look()) == Look())
        var look = Look()
        (look.creature, look.outfit, look.name, look.ruling) = (.bear, .glasses, "Bruno", .grid)
        for preset in Preset.allCases {
            let next = preset.applied(to: look)
            #expect(next.preset == preset)
            #expect(next.creature == .bear && next.outfit == .glasses && next.name == "Bruno" && next.fur == look.fur)
            #expect(next.lettering == (preset == .classic ? .handwritten : .clean))
            // Each is made of colors that the settings offer one by one, and its pen needs no correction.
            #expect(Look.papers.contains(next.paper) && Look.pins.contains(next.pin) && Look.pens.contains(next.pen))
            #expect(next.penTint == next.pen)
            var changed = next
            changed.pin = Tint(hex: 0x123456)
            #expect(changed.preset == nil)
        }
    }

    /// A look that was saved before there was a choice of letters keeps its handwriting.
    @Test func anOlderLookKeepsItsHandwriting() throws {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Look())) as? [String: Any])
        fields["lettering"] = nil
        #expect(try JSONDecoder().decode(Look.self, from: JSONSerialization.data(withJSONObject: fields)) == Look())
    }

    @Test func theLookIsRemembered() throws {
        let name = "sticky-notes-tests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let defaults = try #require(UserDefaults(suiteName: name))
        let settings = Settings(defaults: defaults)
        #expect(settings.look == Look())
        #expect(settings.hasSound)
        var changes = 0
        settings.onLook = { changes += 1 }
        settings.look.creature = .dragon
        settings.look.lettering = .clean
        settings.look.paper = Tint(hex: 0x123456)
        settings.hasSound = false
        settings.volume = 0.2
        #expect(changes == 3)
        let next = Settings(defaults: defaults)
        #expect(next.look == settings.look)
        #expect(!next.hasSound)
        #expect(next.volume == 0.2)
    }

    @Test func oneBadChoiceDoesNotLoseTheOthers() throws {
        let saved = Data(#"{"creature":"unicorn","ruling":"grid","paper":{"red":9,"green":0.5,"blue":0}}"#.utf8)
        let look = try JSONDecoder().decode(Look.self, from: saved)
        #expect(look.creature == .cat)
        #expect(look.ruling == .grid)
        #expect(look.paper == Tint(red: 1, green: 0.5, blue: 0))
        #expect(look.pen == Look().pen)
    }

    @Test(.enabled(if: PaperRenderer.canDraw)) func everyCreatureIsDrawnInItsOwnWay() throws {
        let renderer = try #require(PaperRenderer.shared)
        var pictures: Set<Data> = []
        for creature in Creature.allCases where creature != .none {
            for outfit in Outfit.allCases {
                var look = Look()
                look.creature = creature
                look.outfit = outfit
                let plush = Performer(home: .zero).plush(look, view: CGSize(width: 80, height: 90), feet: CGPoint(x: 40, y: 80), scale: 1)
                pictures.insert(try #require(renderer.picture(of: plush)?.dataProvider?.data) as Data)
            }
        }
        #expect(pictures.count == 5 * Outfit.allCases.count)
    }

    @Test(arguments: Sound.allCases) func aSoundIsShortCleanAndNotTooLoud(sound: Sound) {
        let samples = sound.samples(seed: 1)
        let loudest = samples.map(abs).max() ?? 0
        #expect(loudest > 0.05 && loudest <= 0.5)
        #expect(!samples.contains { !$0.isFinite })
        #expect(Double(samples.count) / Sound.rate <= 1.5)
        // It starts and ends in silence, so it does not click.
        #expect(abs(samples[0]) < 0.01 && abs(samples[samples.count - 1]) < 0.01)
        #expect(samples != sound.samples(seed: 2) || [.arrive, .star, .hop].contains(sound))
        #expect(Sound.wave(samples).count == 44 + samples.count * 2)
    }

    @Test func itStartsAtLoginOnceAndOnlyFromTheApplicationsFolder() {
        let installed = URL(filePath: "/Applications/StickyNotesMCP.app")
        #expect(LoginItem.isFirstStart(app: installed, isTrial: false, hasBeenSet: false))
        #expect(!LoginItem.isFirstStart(app: installed, isTrial: false, hasBeenSet: true))
        #expect(!LoginItem.isFirstStart(app: installed, isTrial: true, hasBeenSet: false))
        #expect(!LoginItem.isFirstStart(app: URL(filePath: "/Users/me/Todo MCP/.build/StickyNotesMCP.app"), isTrial: false, hasBeenSet: false))
    }
}
