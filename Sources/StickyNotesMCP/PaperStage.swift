import AppKit
import SwiftUI

/// The paper with the words on it. Nothing is drawn while nothing moves.
@MainActor
final class PaperStage: NSView {
    /// The curl of a corner nobody touches, and of one the pointer is on.
    static let restingCorner = 17.0
    static let raisedCorner = 34.0

    /// How far the pin and the shadow reach above the paper.
    private static let paperHeadroom = 14.0

    private let paper = MetalView()
    private let clip = FlippedView()
    private let words: NSView
    let creature = CreatureView()
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var hasDrawn = false

    /// Goes a little too far and comes back, as paper does.
    private var height = Spring(150, response: 0.42, damping: 0.78)
    private var corner = Spring(PaperStage.restingCorner, response: 0.32, damping: 0.55)
    private var pin = Spring(0, response: 0.3, damping: 0.6)
    private var roll = Spring(0, response: 0.4)
    private var lift = Spring(1, response: 0.35, damping: 0.85)
    private var pendulum = Pendulum()
    /// What the note will feel, and in how many seconds.
    private var nudges: [(nudge: Pendulum.Nudge, time: Double)] = []
    private var lastMove: (x: Double, time: CFTimeInterval)?

    var look: Look {
        didSet {
            guard look != oldValue else { return }
            creature.look = look
            colorPlainPaper()
            draw()
        }
    }

    var hasPin = true { didSet { if hasPin != oldValue { start() } } }
    /// Whether the user still holds the note. Tests have no mouse button to press.
    var isHeld: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
    /// Called once the paper has the height it was given.
    var onSettled: () -> Void = {}

    init(words: NSView, look: Look) {
        self.words = words
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        pin.precision = 0.002
        clip.clipsToBounds = true
        clip.addSubview(words)
        addSubview(paper)
        addSubview(clip)
        addSubview(creature)
        creature.look = look
        if PaperRenderer.shared == nil { creature.isHidden = true }
        colorPlainPaper()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    /// Without Metal the paper is one flat color.
    private func colorPlainPaper() {
        guard PaperRenderer.shared == nil else { return }
        clip.wantsLayer = true
        clip.layer?.backgroundColor = NSColor(look.paper.color).cgColor
    }

    /// Where the creature rests: on the top edge, to the right of the pin, with its tail still on the paper.
    static let seat = CGPoint(x: Style.margins.leading + Style.width - 54, y: Style.margins.top + 1.5)

    // The creature watches the pointer while it is over the note.
    override func mouseMoved(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        creature.pointer(at: CGPoint(x: place.x, y: bounds.height - place.y))
    }

    override func mouseExited(with event: NSEvent) { creature.pointer(at: nil) }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: What the note does

    func setHeight(_ value: Double, animated: Bool) {
        change(\.height, to: value, animated: animated)
        if height.isAtRest { onSettled() }
    }

    func setPinned(_ isPinned: Bool, animated: Bool) { change(\.pin, to: isPinned ? 0 : 1, animated: animated) }

    func setRolledUp(_ isRolledUp: Bool, animated: Bool) {
        change(\.roll, to: isRolledUp ? 7 : 0, animated: animated)
        change(\.corner, to: isRolledUp ? 0 : Self.restingCorner, animated: animated)
    }

    func raiseCorner(_ isRaised: Bool) {
        guard roll.target == 0 else { return }
        change(\.corner, to: isRaised ? Self.raisedCorner : Self.restingCorner, animated: true)
    }

    /// The user is dragging the note. It hangs from its pin, so its lower end comes after.
    func wasDragged(to x: Double) {
        guard !reducesMotion else { return }
        let now = CACurrentMediaTime()
        if let lastMove, now > lastMove.time, now - lastMove.time < 0.15 {
            pendulum.drag((x - lastMove.x) / (now - lastMove.time))
        }
        lastMove = (x, now)
        lift.target = 1.9
        start()
    }

    /// Something happens to the paper: it swings from its pin, comes off the surface for a moment, and its corner flutters.
    func feel(_ nudge: Pendulum.Nudge, after delay: Double = 0) {
        guard !reducesMotion, window?.isVisible == true else { return }
        nudges.append((nudge, delay))
        start()
    }

    private func stepNudges(_ time: Double) {
        for index in nudges.indices { nudges[index].time -= time }
        for (nudge, _) in nudges.filter({ $0.time <= 0 }) {
            pendulum.knock(nudge)
            // Pressed down by what lands, and freed by what goes.
            lift.velocity += nudge == .landed ? -5 : 9
            if roll.target == 0 { corner.velocity += nudge == .landed ? 170 : 300 }
        }
        nudges.removeAll { $0.time <= 0 }
    }

    /// Takes a key path, because drawing reads the springs before this returns.
    private func change(_ spring: ReferenceWritableKeyPath<PaperStage, Spring>, to value: Double, animated: Bool) {
        if animated, window?.isVisible == true, !reducesMotion {
            self[keyPath: spring].target = value
        } else {
            self[keyPath: spring].jump(to: value)
        }
        start()
    }

    // MARK: Drawing

    private func start() {
        guard link == nil, window?.isVisible == true else { draw(); return }
        lastTime = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime(), time = now - lastTime
        lastTime = now
        if let lastMove, now - lastMove.time > 0.05 { pendulum.letGo() }
        if lastMove != nil, !isHeld() {
            lastMove = nil
            pendulum.letGo()
            lift.target = 1
        }
        let wasSettled = height.isAtRest
        stepNudges(time)
        for spring in [\PaperStage.height, \.corner, \.pin, \.roll, \.lift] { self[keyPath: spring].step(time) }
        pendulum.length = height.value
        pendulum.step(time)
        // Settling makes the window smaller, which draws. Two pictures of different sizes in one update of the screen can
        // come out in the wrong order, so there is only ever one.
        hasDrawn = false
        if !wasSettled, height.isAtRest { onSettled() }
        if !hasDrawn { draw() }
        if lastMove == nil, nudges.isEmpty, [height, corner, pin, roll, lift, pendulum.angle].allSatisfy(\.isAtRest) { stop() }
    }

    /// The paper as it is now, for this view or for a sheet that is peeled off it.
    var sheet: Sheet {
        var sheet = Sheet(look)
        sheet.view = SIMD2(Float(bounds.width), Float(bounds.height))
        sheet.origin = SIMD2(Float(Style.margins.leading), Float(Style.margins.top))
        sheet.size = SIMD2(Float(Style.width), Float(height.value))
        let folded = Float(max(corner.value, 0))
        sheet.tip = SIMD2(folded, folded * 0.86)
        sheet.roll = Float(max(roll.value, 0))
        sheet.lift = Float(max(lift.value, 0.3))
        sheet.pin = Float(pin.value)
        sheet.hasPin = hasPin ? 1 : 0
        sheet.scale = Float(paper.scale)
        return sheet
    }

    private func draw() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // The words show only where there is paper, so they are uncovered as the note unrolls.
        let shown = Style.margins.top + height.value - max(roll.value, 0) * 2
        clip.frame = CGRect(x: 0, y: bounds.height - shown, width: bounds.width, height: shown)
        // Always taller than the paper. The words then never have to be laid out again because the window has grown, which
        // would come a moment late and make them jump.
        let room = CGRect(x: 0, y: 0, width: bounds.width, height: 2_000)
        if words.frame != room { words.frame = room }
        layer?.sublayerTransform = swayTransform
        paper.fitDrawable()
        var sheet = sheet
        sheet.view = SIMD2(Float(paper.frame.width), Float(paper.frame.height))
        sheet.origin.y = Float(Self.paperHeadroom)
        PaperRenderer.shared?.draw(sheet, in: paper.metal)
        hasDrawn = true
    }

    /// Turns everything around the pin.
    private var swayTransform: CATransform3D {
        guard pendulum.angle.value != 0, let layer else { return CATransform3DIdentity }
        let x = bounds.width / 2 - layer.anchorPoint.x * bounds.width
        let y = bounds.height - Style.margins.top - 12 - layer.anchorPoint.y * bounds.height
        return CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(x, y, 0), pendulum.angle.value, 0, 0, 1), -x, -y, 0)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // macOS sends every click inside a Metal view to its window, even where it is clear. So this ends just above
        // the paper, and the windows behind the creature's margin stay in reach.
        paper.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - Style.margins.top + Self.paperHeadroom))
        creature.moveAndDraw()
        draw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        draw()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// The same paper for the mini dialog. The last picture is kept, because the paper seldom changes.
struct PaperBackground: View {
    let look: Look
    private static var last: (look: SIMD4<Float>, picture: CGImage?)?

    private var picture: CGImage? {
        // Lines would run through the small text of the dialog, so its paper is always plain.
        var plain = look
        plain.ruling = .plain
        if let last = Self.last, last.look == plain.paperVector { return last.picture }
        var sheet = Sheet(plain)
        sheet.view = SIMD2(400, 900)
        // Its edges are out of sight.
        sheet.origin = SIMD2(-40, -60)
        sheet.size = SIMD2(500, 1_100)
        let picture = PaperRenderer.shared?.picture(of: sheet)
        Self.last = (plain.paperVector, picture)
        return picture
    }

    var body: some View {
        look.paper.color.overlay(alignment: .top) {
            if let picture { Image(decorative: picture, scale: 2) }
        }
        .clipped()
    }
}
