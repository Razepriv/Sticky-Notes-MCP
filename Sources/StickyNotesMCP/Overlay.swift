import AppKit
import Metal

/// A clear window for things that leave the note. Clicks go through it, and it closes when its scene is over.
@MainActor
final class Overlay: NSPanel {
    private let canvas: MetalView
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    /// Draws the next moment. Returns false when the scene is over.
    private var scene: ((CAMetalLayer, Double) -> Bool)?
    private var onEnd: () -> Void = {}

    init(frame: CGRect, above note: NSWindow) {
        canvas = MetalView(frame: CGRect(origin: .zero, size: frame.size))
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        level = note.level
        collectionBehavior = note.collectionBehavior
        animationBehavior = .none
        contentView = canvas
        setAccessibilityElement(false)
        order(.above, relativeTo: note.windowNumber)
        canvas.fitDrawable()
    }

    override var canBecomeKey: Bool { false }

    /// macOS moves a window that reaches past the top of the screen down onto it. What is drawn here has to stay where
    /// it belongs on the note, even if part of it is out of sight.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    func play(_ scene: @escaping (CAMetalLayer, Double) -> Bool, onEnd: @escaping () -> Void) {
        self.scene = scene
        self.onEnd = onEnd
        // The first moment is on screen before the note below it changes.
        _ = scene(canvas.metal, 0)
        lastTime = CACurrentMediaTime()
        let link = canvas.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime(), time = min(now - lastTime, 0.05)
        lastTime = now
        if scene?(canvas.metal, time) == false { end() }
    }

    func end() {
        guard scene != nil else { return }
        link?.invalidate()
        link = nil
        scene = nil
        orderOut(nil)
        onEnd()
        onEnd = {}
    }
}

/// How a torn-off strip crumples, falls, and bounces. Lengths are in points, and y points down.
struct Toss {
    private(set) var ball: Ball
    private(set) var time = 0.0
    private(set) var bounces = 0
    private var velocity: SIMD2<Double>
    private let start: SIMD2<Double>
    /// Where the creature holds it until it lets go. Nil if nobody holds it.
    private let hold: SIMD2<Double>?
    private(set) var isHeld: Bool
    private var turning: Double
    private var position: SIMD2<Double>
    private let floor: Double

    static let crumpling = 0.42
    private static let longestHold = 1.5
    private static let gravity = 2_300.0
    private static let fading = 0.35
    private static let longest = 4.0
    private var fadeStart: Double?

    /// `push` is from -1 to 1: how hard it is thrown to the left or right.
    init(strip: CGRect, hold: CGPoint? = nil, view: CGSize, push: Double, seed: Double, look: Look = Look()) {
        position = SIMD2(strip.midX, strip.midY)
        start = position
        self.hold = hold.map { SIMD2($0.x, $0.y) }
        isHeld = hold != nil
        isBehindHolder = hold != nil
        floor = view.height
        velocity = SIMD2(push * 115, hold == nil ? -330 : -430)
        turning = push * 9
        ball = Ball(look)
        ball.view = SIMD2(Float(view.width), Float(view.height))
        ball.center = SIMD2(Float(strip.midX), Float(strip.midY))
        ball.size = SIMD2(Float(strip.width), Float(strip.height))
        // A bigger strip makes a bigger ball.
        ball.radius = Float(min(24, max(14, (strip.width * strip.height).squareRoot() * 0.16)))
        ball.seed = Float(seed)
    }

    var isOver: Bool { fadeStart.map { time >= $0 + Self.fading } ?? (time > Self.longest) }

    /// Which part of the paper it was, so that the grain and the lines go on without a seam.
    mutating func tear(from corner: CGPoint, of paper: CGSize) {
        ball.place = SIMD2(Float(corner.x), Float(corner.y))
        ball.sheet = SIMD2(Float(paper.width), Float(paper.height))
    }

    /// Whether the creature is in front of it. It is until the ball is at the top of its throw, clear of its ears.
    private(set) var isBehindHolder: Bool

    /// The creature throws it.
    mutating func letGo() { isHeld = false }

    mutating func step(_ dt: Double) {
        time += dt
        if time > Self.longestHold { isHeld = false }
        let part = min(1, time / Self.crumpling)
        ball.crumple = Float(part * part * (3 - 2 * part))
        if isHeld, let hold {
            position = start + (hold - start) * Double(ball.crumple)
        } else if part < 1, hold == nil {
            // Lifted off the note while it is crumpled.
            position.y -= 34 * dt
        } else {
            velocity.y += Self.gravity * dt
            // For good: it goes up again after each bounce.
            if velocity.y >= 0 { isBehindHolder = false }
            position += velocity * dt
            ball.spin += Float(turning * dt)
            let lowest = floor - Double(ball.radius)
            if position.y > lowest, velocity.y > 0 {
                position.y = lowest
                velocity.y *= -0.42
                velocity.x *= 0.7
                turning *= 0.75
                bounces += 1
                if bounces == 3 { fadeStart = time }
            }
        }
        if let fadeStart { ball.opacity = Float(max(0, 1 - (time - fadeStart) / Self.fading)) }
        ball.center = SIMD2(Float(position.x), Float(position.y))
    }
}

/// A sheet on its way off the pad. The pointer holds its corner, and letting go turns it over or lets it fall back.
struct Peel {
    enum End { case turned, fellBack }

    private static let narrowest = 24.0
    private static let widest = 58.0

    private(set) var x: Spring
    private(set) var y: Spring
    /// The radius of the bend. Air gets under a sheet that goes fast, and makes it wider.
    private(set) var bend = Spring(Peel.narrowest, response: 0.3)
    private let rest: CGSize
    private let size: CGSize
    private(set) var isHeld = true
    private(set) var end: End?
    private var last: Double?

    init(size: CGSize, rest: CGSize) {
        self.size = size
        self.rest = rest
        x = Spring(rest.width, response: 0.5)
        y = Spring(rest.height, response: 0.5)
    }

    /// How far the sheet is over: 1 when the last of it leaves the pad.
    var progress: Double { min(1, (x.value * size.width + y.value * size.height) / (2 * (size.width * size.width + size.height * size.height))) }

    /// It fades while it turns over, so that it does not lie across the rest of the screen.
    var opacity: Double { end == .turned ? max(0, min(1, (0.94 - progress) / 0.28)) : 1 }

    /// Its shadow on the pad is gone by the time the pad moves, because it is drawn for a pad that hangs still.
    var shade: Double { end == .turned ? max(0, min(1, (0.6 - progress) / 0.22)) : 1 }

    var isOver: Bool { end != nil && (opacity <= 0 || x.isAtRest && y.isAtRest) }

    mutating func pull(_ moved: CGSize) {
        guard isHeld else { return }
        x.jump(to: max(4, rest.width - moved.width))
        y.jump(to: max(4, rest.height - moved.height))
    }

    /// Decided by where the corner is going, not by where it is. A plain click turns the page too.
    mutating func letGo(_ moved: CGSize, velocity: CGSize) {
        guard isHeld else { return }
        isHeld = false
        let isClick = abs(moved.width) < 4 && abs(moved.height) < 4
        x.velocity = isClick ? 0 : -velocity.width
        y.velocity = isClick ? 0 : -velocity.height
        let landing = CGSize(width: Spring.landing(from: x.value, velocity: x.velocity),
                             height: Spring.landing(from: y.value, velocity: y.velocity))
        let goal = (landing.width * size.width + landing.height * size.height) / (size.width * size.width + size.height * size.height)
        end = isClick || goal > 0.62 ? .turned : .fellBack
        if end == .turned {
            // Slow enough to watch it go. A bigger sheet is heavier, and takes longer.
            let response = 0.85 * min(1.25, max(0.9, (size.height / 260).squareRoot()))
            x.response = response
            y.response = response
        } else {
            // It drops onto the pad, and springs up once more.
            x.damping = 0.72
            y.damping = 0.72
        }
        x.target = end == .turned ? size.width * 2.1 : rest.width
        y.target = end == .turned ? size.height * 2.1 : rest.height
    }

    mutating func step(_ time: Double) {
        // The pointer moves the corner while it is held, so its speed is measured.
        let here = hypot(x.value, y.value)
        let speed = isHeld ? abs(here - (last ?? here)) / max(time, 0.001) : hypot(x.velocity, y.velocity)
        last = here
        bend.target = min(Self.widest, Self.narrowest + speed * 0.03)
        bend.step(time)
        guard !isHeld else { return }
        x.step(time)
        y.step(time)
    }
}
