import AppKit

/// Draws the creature where it is, and nothing while it keeps still. It is a small view that moves over the note, so
/// only a small picture is drawn.
@MainActor
final class CreatureView: MetalView {
    // No wider than the creature, because clicks do not go through it, not even where it is clear.
    private static let size = CGSize(width: 104, height: 176)
    private static let feet = CGPoint(x: 52, y: 108)
    /// What it covers, for clicks.
    private static let standing = CGRect(x: -18, y: -46, width: 36, height: 48)
    private static let lying = CGRect(x: -34, y: -34, width: 70, height: 36)

    private var performer = Performer(home: .zero)
    private var link: CADisplayLink?
    private var blinking: Timer?
    private var lastTime: CFTimeInterval = 0
    private var blinks = 0
    private var drawn: Plush?

    var look = Look() {
        didSet {
            guard look != oldValue else { return }
            isHidden = look.creature == .none || PaperRenderer.shared == nil
            toolTip = look.name.isEmpty ? nil : look.name
            wake()
        }
    }
    /// Where things are, in the window with y pointing down.
    var scene: () -> Performer.Scene = { Performer.Scene(home: .zero) }
    var onEvent: (Performer.Event) -> Void = { _ in }
    var onPet: () -> Void = {}

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        setAccessibilityElement(false)
        toolTip = look.name
    }

    /// Someone else has to do the show if this is false.
    var canPerform: Bool {
        !isHidden && window?.isVisible == true && PaperRenderer.shared != nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var position: CGPoint { performer.position }
    /// Whether it has nothing to do.
    var isIdle: Bool { isHidden || performer.isIdle }

    /// Its picture, for a scene in front of the note, and the picture's top left corner in the window.
    var portrait: (creature: Plush, corner: CGPoint) {
        (performer.plush(look, view: Self.size, feet: Self.feet, scale: scale),
         CGPoint(x: performer.position.x - Self.feet.x, y: performer.position.y - Self.feet.y))
    }

    func strike(_ id: String) { act { $0.strike(id) } }
    func toss(_ id: String) { act { $0.toss(id) } }
    func cancel(_ id: String) { act { $0.cancel(id) } }
    func cheer() { if canPerform { act { $0.cheer() } } }
    func notice() { if canPerform { act { $0.notice() } } }

    func setAsleep(_ isAsleep: Bool) { if performer.isAsleep != isAsleep { act { $0.isAsleep = isAsleep } } }

    /// Nil when the pointer has left the note.
    func pointer(at place: CGPoint?) {
        guard canPerform, performer.pointer != place else { return }
        act { $0.pointer = place }
    }

    /// Skips the rest of the show.
    func finish() {
        let events = performer.finishAll()
        events.forEach(onEvent)
        wake()
    }

    /// For a note that is hidden or shown again.
    func reset() {
        finish()
        performer.reset(to: scene().home)
        stop()
        moveAndDraw()
    }

    private func act(_ change: (inout Performer) -> Void) {
        change(&performer)
        wake()
    }

    private func wake() {
        guard canPerform else { performer.reset(to: scene().home); moveAndDraw(); return }
        if blinking == nil {
            let timer = Timer(timeInterval: 4.6, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.canPerform, !self.performer.isAsleep else { return }
                    self.blinks += 1
                    let stirs = self.blinks.isMultiple(of: 3)
                    self.act {
                        $0.startBlinking()
                        if stirs { $0.stir() }
                    }
                }
            }
            timer.tolerance = 1.8
            RunLoop.main.add(timer, forMode: .common)
            blinking = timer
        }
        guard link == nil else { return }
        lastTime = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(tick))
        // Smooth enough, and half the work on a screen that could show 120.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
        if !canPerform {
            blinking?.invalidate()
            blinking = nil
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard canPerform else { reset(); return }
        let now = CACurrentMediaTime(), time = min(now - lastTime, 0.05)
        lastTime = now
        let events = performer.step(time, in: scene())
        moveAndDraw()
        events.forEach(onEvent)
        if performer.isAtRest { stop() }
    }

    func moveAndDraw() {
        guard !isHidden, let superview else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if performer.isIdle { performer.settle(at: scene().home) }
        let place = performer.position
        let corner = CGPoint(x: place.x - Self.feet.x, y: superview.bounds.height - place.y + Self.feet.y - Self.size.height)
        if frame.origin != corner { setFrameOrigin(corner) }
        fitDrawable()
        let plush = performer.plush(look, view: Self.size, feet: Self.feet, scale: scale)
        guard plush != drawn else { return }
        drawn = plush
        PaperRenderer.shared?.draw(plush, in: metal)
    }

    // MARK: Petting

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, performer.isIdle, let superview else { return nil }
        let place = CGPoint(x: point.x - performer.position.x, y: superview.bounds.height - point.y - performer.position.y)
        return (performer.isLying ? Self.lying : Self.standing).contains(place) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        act { $0.pet() }
        onPet()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawn = nil
        moveAndDraw()
    }
}
