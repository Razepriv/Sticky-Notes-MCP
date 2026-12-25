import AppKit
import Metal
import SwiftUI
import TodoCore

/// Floats above other windows, or sits below them, without ever taking the focus from the app in use.
final class NotePanel: NSPanel {
    var makeMenu: () -> NSMenu = { NSMenu() }
    /// Called for every press on the note, before the note acts on it.
    var onPress: () -> Void = {}

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Style.width, height: 60),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Sticky Notes MCP"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // The paper draws its own shadow.
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
        // A click on the note takes the keyboard only where a text field needs it, so typing goes on in the editor.
        becomesKeyOnlyIfNeeded = true
        // Light even in dark mode, so that the dialog's popover, arrow included, stays light.
        appearance = NSAppearance(named: .aqua)
    }

    // Borderless windows refuse the keyboard by default. The dialog needs it to copy text, which is why this is true,
    // and becomesKeyOnlyIfNeeded keeps it from taking the keyboard for other clicks.
    override var canBecomeKey: Bool { true }

    // Caught here because SwiftUI's views would take the click before the window's own menu.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown { onPress() }
        if event.opensMenu, let contentView {
            NSMenu.popUpContextMenu(makeMenu(), with: event, for: contentView)
        } else {
            super.sendEvent(event)
        }
    }
}

extension NSEvent {
    /// A right click, or a click with the control key, which open the note's menu.
    var opensMenu: Bool {
        type == .rightMouseDown || (type == .leftMouseDown && modifierFlags.contains(.control))
    }
}

/// Puts the note where the user wants it: on top, on the desktop, or under a menu bar icon. On the desktop it lies
/// behind the other windows. A click brings it in front of them, and it goes back once the user is done with it.
@MainActor
final class NoteWindow: NSObject, NSWindowDelegate {
    let panel = NotePanel()
    private let model: NoteModel
    private let makeMenu: () -> NSMenu
    private var statusItem: NSStatusItem?
    private var clicksElsewhere: Any?
    /// Whether the note hangs from its icon, and shows only after a click on it.
    private var isHanging = false
    private var visit: Visit?
    private var visitTimer: Timer?
    /// Whether the user has something open that belongs to the note, such as the settings.
    var isInUse: () -> Bool = { false }
    /// True while the app itself moves the note. Those moves are not the user's, so they are not remembered.
    private var isMovingItself = false
    private var stage: PaperStage!
    /// The paper's size, which is the window's without the margins around it.
    private var paperSize = CGSize(width: Style.width, height: 150)
    /// Where the rows are, in the window, with y pointing down.
    private var rows: [String: CGRect] = [:]
    /// Where the lines of their titles are.
    private var lines: [String: [CGRect]] = [:]
    private var overlays: Set<Overlay> = []
    /// The line the creature has torn off and still holds.
    private var heldToss: HeldToss?
    private let player: Player
    /// The sheet whose corner the user holds, or that is falling back.
    private var peeling: PeelingSheet?
    /// The sheet that still lies on the note. The paper below keeps its size until it has left.
    private var covering: PeelingSheet?
    /// The size the words below that sheet need.
    private var nextSize: CGSize?

    /// One level below normal windows: above the desktop's icons, and still clickable.
    private static let desktopLevel = NSWindow.Level(NSWindow.Level.normal.rawValue - 1)

    init(model: NoteModel, openSettings: @escaping () -> Void = {}, makeMenu: @escaping () -> NSMenu) {
        self.model = model
        self.makeMenu = makeMenu
        player = Player(settings: model.settings)
        super.init()
        panel.makeMenu = makeMenu
        panel.onPress = { [weak self] in self?.comeForward(isCalled: false) }
        panel.delegate = self
        let actions = NoteActions(pin: { [weak self] in self?.togglePin() }, corner: { [weak self] in self?.touchCorner($0) },
                                  place: { [weak self] in self?.rows[$0] = $1; if $1 == nil { self?.lines[$0] = nil } },
                                  lines: { [weak self] in self?.lines[$0] = $1 }, settings: openSettings)
        let host = NSHostingView(rootView: NoteView(model: model, actions: actions) { [weak self] in self?.resize(to: $0) })
        // The window's size is set here, by `resize`, and not by SwiftUI.
        host.sizingOptions = []
        stage = PaperStage(words: host, look: model.settings.look)
        stage.onSettled = { [weak self] in self?.fitWindow() }
        stage.setPinned(model.settings.place != .onTop, animated: false)
        stage.setRolledUp(model.settings.isRolledUp, animated: false)
        panel.contentView = stage
        fitWindow()
        connectCreature()
        // The note lives as long as the app, so the observer is not removed.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let isOther = app?.processIdentifier != ProcessInfo.processInfo.processIdentifier
            MainActor.assumeIsolated { if isOther { self?.anotherAppCameForward() } }
        }
    }

    /// Call after the user picks another place.
    func applyPlace() {
        hideAttached()
        endShows()
        endVisit()
        isHanging = model.settings.place == .menuBar
        stage.hasPin = !isHanging
        // Pushed in, it holds the note on the desktop.
        stage.setPinned(model.settings.place != .onTop, animated: true)
        rollStage()
        // A note on the desktop can be covered by windows, so it has an icon too.
        if model.settings.place == .onTop {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        } else {
            if statusItem == nil { statusItem = newStatusItem() }
            updateCount()
        }
        if isHanging {
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.orderOut(nil)
        } else {
            let isOnTop = model.settings.place == .onTop
            panel.level = isOnTop ? .floating : Self.desktopLevel
            panel.collectionBehavior = isOnTop
                ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .ignoresCycle]
            moveToCorner()
            panel.orderFrontRegardless()
            stage.creature.reset()
        }
    }

    /// For when the user asks for the note from somewhere else: the app's icon, the menu bar, or the settings.
    func show() {
        if isHanging { showAttached(); return }
        moveToCorner()
        comeForward(isCalled: true)
        panel.orderFrontRegardless()
    }

    // MARK: Coming forward

    /// Whether the note on the desktop is in front of the other windows for now.
    var isForward: Bool { visit != nil }

    /// How long the note on the desktop stays in front.
    struct Visit {
        /// Seconds without the pointer on the note after which the user is done with it.
        static let patience = 2.5
        /// The app that was in front may become active again just after the user has called the note.
        static let settling = 1.0

        /// Called from elsewhere, the note waits until the pointer has been on it.
        let isCalled: Bool
        private var age = 0.0
        private var away = 0.0
        private var hasMet: Bool

        init(isCalled: Bool) {
            self.isCalled = isCalled
            hasMet = !isCalled
        }

        /// The user has clicked the note.
        mutating func meet() { hasMet = true }

        /// Returns true once the user is done.
        mutating func pass(_ time: Double, isOver: Bool, isBusy: Bool) -> Bool {
            age += time
            if isOver { hasMet = true }
            away = isOver || isBusy || !hasMet ? 0 : away + time
            return away >= Self.patience
        }

        /// Whether another app coming forward means that the user has gone there.
        var endsWithAnotherApp: Bool { !isCalled || age > Self.settling }
    }

    private func comeForward(isCalled: Bool) {
        guard model.settings.place == .onDesktop else { return }
        if !isCalled { visit?.meet() }
        guard visit == nil else { return }
        visit = Visit(isCalled: isCalled)
        panel.level = .floating
        panel.orderFrontRegardless()
        watchClicks()
        let interval = 0.25
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.visit?.pass(interval, isOver: self.isPointerOver, isBusy: self.isBusy) == true { self.goBack() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        visitTimer = timer
    }

    private var isPointerOver: Bool {
        let paper = CGRect(x: paperCorner.x, y: paperCorner.y - paperSize.height, width: paperSize.width, height: paperSize.height)
        return paper.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation)
    }

    /// Something is still going on that the user wants to see to the end, or can still take back.
    private var isBusy: Bool {
        NSEvent.pressedMouseButtons != 0 || model.detailID != nil || !model.approvals.isEmpty || !overlays.isEmpty
            || heldToss != nil || !stage.creature.isIdle || isInUse()
    }

    private func anotherAppCameForward() {
        if visit?.endsWithAnotherApp == true { goBack() }
    }

    /// Behind the other windows again.
    private func goBack() {
        guard visit != nil else { return }
        endVisit()
        panel.level = Self.desktopLevel
        overlays.forEach { $0.level = Self.desktopLevel }
    }

    private func endVisit() {
        visit = nil
        visitTimer?.invalidate()
        visitTimer = nil
        stopWatchingClicks()
    }

    func updateCount() {
        guard let button = statusItem?.button else { return }
        let count = model.waitingCount
        let title = count == 0 ? "" : " \(count)"
        if button.title != title { button.title = title }
        button.setAccessibilityLabel("Sticky Notes MCP, \(count) waiting")
    }

    // MARK: Position

    /// The words need more or less paper. The window is always as big as the paper is or will be, so nothing is cut off
    /// while the paper follows, and `fitWindow` takes in what is left over.
    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if covering != nil { nextSize = size; return }
        guard size != paperSize else { return }
        let tallest = max(paperSize.height, size.height)
        paperSize = size
        placeWindow(height: tallest)
        rollStage()
        stage.setHeight(size.height, animated: true)
    }

    private func fitWindow() { placeWindow(height: paperSize.height) }

    private func rollStage() {
        if model.settings.isRolledUp, model.settings.place != .menuBar { stage.creature.finish() }
        stage.setRolledUp(model.settings.isRolledUp && model.settings.place != .menuBar, animated: true)
    }

    private func placeWindow(height: CGFloat) {
        let size = CGSize(width: paperSize.width, height: height)
        let origin: CGPoint
        if model.settings.place == .menuBar {
            guard let icon = originUnderIcon(size) else { return }
            origin = icon
        } else {
            origin = Self.origin(corner: model.settings.corner, size: size, screens: screens)
        }
        let frame = Self.windowFrame(paper: CGRect(origin: origin, size: size))
        if frame != panel.frame { movedByApp { panel.setFrame(frame, display: true) } }
    }

    private func moveToCorner() { fitWindow() }

    /// Room above the paper for the creature.
    private var headroom: CGFloat { model.settings.look.creature == .none ? 0 : Style.headroom }

    /// Where the paper may go.
    private var screens: [CGRect] {
        NSScreen.screens.map { screen in
            var frame = screen.visibleFrame
            frame.size.height -= headroom
            return frame
        }
    }

    /// The window is bigger than the paper by the margins.
    static func windowFrame(paper: CGRect) -> CGRect {
        let margins = Style.margins
        return CGRect(x: paper.minX - margins.leading, y: paper.minY - margins.bottom,
                      width: paper.width + margins.leading + margins.trailing,
                      height: paper.height + margins.top + margins.bottom)
    }

    /// The paper's top left corner on the screen.
    private var paperCorner: CGPoint {
        CGPoint(x: panel.frame.minX + Style.margins.leading, y: panel.frame.maxY - Style.margins.top)
    }

    /// The bottom left corner for a note whose top left is at `corner`. The note goes to the screen it overlaps most,
    /// so one dragged partly off an edge comes back onto it. Without a corner, or when it overlaps no screen (the screen
    /// is gone, say), it goes to the top right of the main screen. A note that would hang off the screen is moved back.
    static func origin(corner: CGPoint?, size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let main = screens.first else { return .zero }
        let saved = corner.flatMap { corner -> (CGPoint, CGRect)? in
            let note = CGRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
            guard let screen = screens.max(by: { overlap($0, note) < overlap($1, note) }), overlap(screen, note) > 0
            else { return nil }
            return (corner, screen)
        }
        let (corner, screen) = saved ?? (CGPoint(x: main.maxX - size.width - 20, y: main.maxY - 20), main)
        let x = min(max(corner.x, screen.minX), max(screen.minX, screen.maxX - size.width))
        let y = min(max(corner.y - size.height, screen.minY), screen.maxY - size.height)
        return CGPoint(x: x, y: y)
    }

    private static func overlap(_ screen: CGRect, _ note: CGRect) -> CGFloat {
        let shared = screen.intersection(note)
        return shared.width * shared.height
    }

    /// Runs a move the app makes itself. Such a move is never remembered as the user's corner.
    private func movedByApp(_ move: () -> Void) {
        let was = isMovingItself
        isMovingItself = true
        defer { isMovingItself = was }
        move()
    }

    /// Only the user's own drags are remembered, not the moves the app makes.
    func windowDidMove(_ notification: Notification) {
        guard model.settings.place != .menuBar, !isMovingItself, NSEvent.pressedMouseButtons & 1 == 1 else { return }
        stage.wasDragged(to: panel.frame.minX)
        let corner = paperCorner
        if model.settings.corner != corner { model.settings.corner = corner }
    }

    /// Screens came or went: the note is placed again, on a screen that is there.
    private func screensChanged() {
        if model.settings.place == .menuBar {
            if panel.isVisible { fitWindow() }
        } else {
            moveToCorner()
        }
    }

    // MARK: Menu bar

    private func newStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(clickedIcon)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        return item
    }

    @objc private func clickedIcon(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.opensMenu == true {
            hideAttached()
            makeMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        } else if isHanging ? panel.isVisible : isForward {
            if isHanging { hideAttached() } else { goBack() }
        } else {
            show()
        }
    }

    private func showAttached() {
        fitWindow()
        panel.orderFrontRegardless()
        stage.creature.reset()
        watchClicks()
    }

    private func hideAttached() {
        stopWatchingClicks()
        guard isHanging else { return }
        endShows()
        panel.orderOut(nil)
        stage.creature.reset()
        stage.stop()
    }

    // MARK: Clicks elsewhere

    /// One monitor, for the menu bar note and for the desktop note while it is raised. Clicks in the app's own windows
    /// do not reach it, so clicking the note itself keeps it where it is.
    private func watchClicks() {
        guard clicksElsewhere == nil else { return }
        clicksElsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        }
    }

    private func stopWatchingClicks() {
        if let clicksElsewhere { NSEvent.removeMonitor(clicksElsewhere) }
        clicksElsewhere = nil
    }

    private func clickedElsewhere() {
        // The icon's own clicks are for its action, which opens or closes the note. Ignoring them here stops one click
        // from closing the note and opening it again.
        if let icon = statusItem?.button?.window?.frame, icon.contains(NSEvent.mouseLocation) { return }
        if isHanging { hideAttached() } else { goBack() }
    }

    private func originUnderIcon(_ size: CGSize) -> CGPoint? {
        guard let icon = statusItem?.button?.window, let screen = icon.screen ?? NSScreen.main else { return nil }
        let x = min(max(icon.frame.minX, screen.visibleFrame.minX), screen.visibleFrame.maxX - size.width)
        return CGPoint(x: x, y: icon.frame.minY - 4 - headroom - size.height)
    }

    // MARK: Touching the paper

    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || PaperRenderer.shared == nil }

    private func togglePin() {
        model.settings.place = model.settings.place == .onTop ? .onDesktop : .onTop
        applyPlace()
        tap()
        player.play(.pin)
    }

    /// Felt on a trackpad that can do it.
    private func tap() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }

    /// A picture of some of the words, to put on paper that moves.
    private func picture(of view: some View) -> (any MTLTexture)? {
        let renderer = ImageRenderer(content: view.font(model.settings.look.hand(17)).foregroundStyle(model.settings.look.ink)
            .environment(\.colorScheme, .light).environment(\.look, model.settings.look))
        renderer.scale = panel.backingScaleFactor
        return renderer.cgImage.flatMap { PaperRenderer.shared?.texture($0) }
    }

    private func play(on overlay: Overlay, _ scene: @escaping (CAMetalLayer, Double) -> Bool, onEnd: @escaping () -> Void = {}) {
        overlays.insert(overlay)
        overlay.play(scene) { [weak self, weak overlay] in
            if let overlay { self?.overlays.remove(overlay) }
            onEnd()
        }
    }

    // MARK: The creature

    private func connectCreature() {
        let creature = stage.creature
        creature.scene = { [weak self] in
            Performer.Scene(home: PaperStage.seat, lines: { self?.visibleLines($0) }, row: { self?.visibleRow($0) })
        }
        creature.onEvent = { [weak self] in self?.creatureDid($0) }
        creature.onPet = { [weak self] in self?.player.play(.pet) }
        creature.setAsleep(model.items.isEmpty && !model.hasStarToday)
        model.onTicked = { [weak self] item in
            guard let self, panel.isVisible else { return false }
            guard canShow, creature.canPerform, visibleLines(item.id) != nil else { player.play(.pen); return false }
            player.play(.tick)
            creature.strike(item.id)
            return true
        }
        model.onUndone = { creature.cancel($0.id) }
        model.onApproved = { [weak self] item in
            guard let self else { return false }
            guard canShow, creature.canPerform, visibleRow(item.id) != nil else { toss(item); return false }
            creature.toss(item.id)
            return true
        }
        model.onArrival = { [weak self] in
            guard let self else { return }
            creature.setAsleep(false)
            creature.notice()
            player.play(.arrive)
            if showsList { stage.feel(.landed, after: ItemRow.landing) }
        }
        model.onDeparture = { [weak self] in
            guard let self, showsList else { return }
            // Once the rows have moved up. By then the creature is back on the note after its throw.
            stage.feel(.lightened, after: 0.3)
        }
        model.onStar = { [weak self] in
            creature.cheer()
            self?.player.play(.star)
        }
        model.settings.onLook = { [weak self] in
            guard let self else { return }
            let was = stage.look
            stage.look = model.settings.look
            // The note moves down if it gets a creature that would not fit above it.
            if (was.creature == .none) != (stage.look.creature == .none) { fitWindow() }
        }
    }

    /// Whether there is a list in sight for the creature to work on.
    private var canShow: Bool { showsList && peeling == nil }

    private var showsList: Bool {
        panel.isVisible && model.page == .list && (model.settings.place == .menuBar || !model.settings.isRolledUp)
    }

    /// A row that has been scrolled out of sight has no place.
    private func visibleRow(_ id: String) -> CGRect? {
        guard canShow, let row = rows[id], row.minY >= Style.margins.top - 1, row.maxY <= Style.margins.top + paperSize.height + 1
        else { return nil }
        return row
    }

    private func visibleLines(_ id: String) -> [CGRect]? { visibleRow(id) == nil ? nil : lines[id].flatMap { $0.isEmpty ? nil : $0 } }

    private func creatureDid(_ event: Performer.Event) {
        switch event {
        case .penDown: player.play(.pen)
        case .landed: player.play(.hop)
        case .cheered: break
        case .ink(let id, let part): if model.ink[id] != nil { model.ink[id] = part }
        case .struck(let id): if model.ink[id] != nil { model.ink[id] = 1 }
        case .torn(let id):
            if let item = model.items.first(where: { $0.id == id }) { heldToss = toss(item, by: stage.creature) }
            model.tear(id)
        case .thrown(let id):
            if let heldToss { heldToss.toss.letGo(); player.play(.whoosh) }
            heldToss = nil
            model.release(id)
            stage.creature.setAsleep(model.items.isEmpty && !model.hasStarToday)
        }
    }

    /// Everything that is under way is over at once.
    private func endShows() {
        overlays.forEach { $0.end() }
        stage.creature.finish()
        heldToss = nil
    }

    /// An approved line is torn off, crumpled, and thrown away. The creature holds it first, if there is one.
    @discardableResult
    private func toss(_ item: Item, by creature: CreatureView? = nil) -> HeldToss? {
        guard !isStill, canShow, let row = visibleRow(item.id), let screen = panel.screen else { return nil }
        let strip = CGRect(x: Style.margins.leading, y: row.minY, width: Style.width, height: row.height)
        guard let words = picture(of: ItemRow(model: model, item: item, isPicture: true)
            .padding(.horizontal, 14).frame(width: Style.width)) else { return nil }
        let above: CGFloat = 130, beside: CGFloat = 330
        let top = panel.frame.maxY - strip.minY + above
        let bottom = min(screen.visibleFrame.minY, panel.frame.minY)
        let frame = CGRect(x: panel.frame.minX + strip.midX - beside, y: bottom, width: beside * 2, height: top - bottom)
        // From the note's window to the overlay.
        let hold = creature.map {
            CGPoint(x: $0.position.x + Performer.hold.x - strip.midX + beside, y: $0.position.y - Performer.hold.y - strip.minY + above)
        }
        var toss = Toss(strip: CGRect(x: beside - strip.width / 2, y: above, width: strip.width, height: strip.height), hold: hold,
                        view: frame.size, push: .random(in: -1...1), seed: .random(in: 0...90), look: model.settings.look)
        // So that its first moment looks just like the paper it covers.
        toss.tear(from: CGPoint(x: 0, y: strip.minY - Style.margins.top), of: paperSize)
        let held = HeldToss(toss)
        var isFirst = true, wasInFront = false
        player.play(.crumple)
        play(on: Overlay(frame: frame, above: panel), { [weak self] layer, time in
            let bounces = held.toss.bounces
            held.toss.step(time)
            if held.toss.bounces > bounces { self?.player.play(.bounce) }
            // The creature goes to the front together with the line it tears off, and back to the note once it has
            // thrown it. Both pictures of it show for one frame at each change, so that it never blinks.
            let isInFront = held.toss.isBehindHolder
            var holder: (creature: Plush, corner: CGPoint)?
            if isInFront || wasInFront, let self, let creature {
                holder = creature.portrait
                holder?.corner.x += panel.frame.minX - frame.minX
                holder?.corner.y += frame.maxY - panel.frame.maxY
                creature.alphaValue = isInFront && !isFirst ? 0 : 1
            }
            PaperRenderer.shared?.draw(held.toss.ball, words: words, holder: holder, in: layer)
            isFirst = false
            wasInFront = isInFront
            return !held.toss.isOver
        }, onEnd: { if wasInFront { creature?.alphaValue = 1 } })
        return held
    }

    private func touchCorner(_ touch: NoteActions.Corner) {
        switch touch {
        case .hover(let isOver):
            if peeling == nil { stage.raiseCorner(isOver) }
        case .pull(let moved):
            if peeling == nil, !isStill, hypot(moved.width, moved.height) >= 4 { startPeeling() }
            peeling?.peel.pull(moved)
        case .letGo(let moved, let velocity):
            if isStill { turnPage(); return }
            if peeling == nil { startPeeling() }
            peeling?.peel.letGo(moved, velocity: velocity)
            if peeling?.peel.end == .turned { peeling = nil; tap(); player.play(.page) }
        case .turn:
            if isStill { turnPage(); return }
            guard peeling == nil else { return }
            startPeeling()
            peeling?.peel.letGo(.zero, velocity: .zero)
            peeling = nil
            player.play(.page)
        }
    }

    private func turnPage() {
        model.detailID = nil
        model.page = model.page == .list ? .stars : .list
    }

    /// The sheet is out of the way, so the paper gets the size of the page that is on it now.
    private func uncover() {
        covering = nil
        if let size = nextSize { nextSize = nil; resize(to: size) }
    }

    /// Puts a picture of the page on a sheet above the note, and the other page on the note below it.
    private func startPeeling() {
        // The last sheet may still be on its way.
        uncover()
        stage.setHeight(paperSize.height, animated: false)
        // The rows go out of sight, so the creature stops what it is doing.
        stage.creature.finish()
        let page = model.page, size = paperSize
        // Wide enough for the flags that stick out.
        let pictureSize = CGSize(width: size.width + 12, height: size.height)
        var sheet = stage.sheet
        guard panel.isVisible, let words = picture(of: NotePage(model: model, page: page, isPicture: true)
            .frame(width: pictureSize.width, height: size.height, alignment: .topLeading)) else { return }
        let paper = CGRect(x: paperCorner.x, y: paperCorner.y - size.height, width: size.width, height: size.height)
        // Room for the sheet to turn over to the top left.
        let frame = CGRect(x: paper.minX - size.width, y: paper.minY - 30, width: size.width * 2 + 24, height: size.height * 2 + 30)
        sheet.view = SIMD2(Float(frame.width), Float(frame.height))
        sheet.origin = SIMD2(Float(size.width), Float(size.height))
        sheet.size = SIMD2(Float(size.width), Float(size.height))
        sheet.picture = SIMD2(Float(pictureSize.width), Float(pictureSize.height))
        sheet.radius = 24
        sheet.hasPad = 0
        let held = PeelingSheet(Peel(size: size, rest: CGSize(width: Double(sheet.tip.x), height: Double(sheet.tip.y))))
        peeling = held
        covering = held
        let creature = stage.creature.isHidden ? nil : stage.creature
        var framesLeft = 5, hasLeft = false, isFirst = true
        play(on: Overlay(frame: frame, above: panel), { [weak self] layer, time in
            held.peel.step(time)
            sheet.tip = SIMD2(Float(max(held.peel.x.value, 0)), Float(max(held.peel.y.value, 0)))
            sheet.opacity = Float(held.peel.opacity)
            sheet.shade = Float(held.peel.shade)
            sheet.radius = Float(held.peel.bend.value)
            // The pad gives way as the last of the sheet comes off it.
            if held.peel.end == .turned, held.peel.shade == 0, !hasLeft {
                hasLeft = true
                self?.stage.feel(.turned)
                if self?.covering === held { self?.uncover() }
            }
            var holder: (creature: Plush, corner: CGPoint)?
            if let self, let creature {
                holder = creature.portrait
                holder?.corner.x += panel.frame.minX - frame.minX
                holder?.corner.y += frame.maxY - panel.frame.maxY
                // Both pictures of it show for a moment at each change, so that it never blinks.
                creature.alphaValue = isFirst || held.peel.isOver || held.peel.end == .turned && held.peel.progress > 0.85 ? 1 : 0
            }
            isFirst = false
            PaperRenderer.shared?.draw(sheet, words: words, holder: holder, in: layer)
            guard held.peel.isOver else { return true }
            guard held.peel.end == .fellBack else { return false }
            // The page comes back under its sheet, and the sheet stays until it is there.
            if framesLeft == 5 { self?.model.page = page }
            framesLeft -= 1
            return framesLeft > 0
        }, onEnd: { [weak self] in
            creature?.alphaValue = 1
            guard let self else { return }
            if peeling === held {
                // Closed early, or fallen back: either way the user did not turn the page.
                model.page = page
                peeling = nil
            }
            if covering === held { uncover() }
        })
        turnPage()
        stage.raiseCorner(false)
    }
}

/// Shared by the creature, which throws it, and the scene, which draws it.
@MainActor
private final class HeldToss {
    var toss: Toss
    init(_ toss: Toss) { self.toss = toss }
}

/// Shared by the pointer, which pulls the sheet, and the scene, which draws it.
@MainActor
private final class PeelingSheet {
    var peel: Peel
    init(_ peel: Peel) { self.peel = peel }
}
