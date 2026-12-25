import Foundation

/// What the creature does, moment by moment. It rests lying on the paper's top edge, and gets up to work. There is one queue, so it never does two things at once, and each step
/// starts from where it is. Places are in points in the note's window, with y pointing down.
struct Performer {
    enum Event: Equatable {
        /// How much of a title is crossed out.
        case ink(String, Double)
        case struck(String)
        /// It has torn the line off and holds it.
        case torn(String)
        case thrown(String)
        case penDown, landed, cheered
    }

    /// Where things are right now. A row that is gone or scrolled out of sight has no place.
    struct Scene {
        var home: CGPoint
        var lines: (String) -> [CGRect]? = { _ in nil }
        var row: (String) -> CGRect? = { _ in nil }
    }

    private enum Spot: Equatable { case home, title(String), row(String) }

    private enum Job: Equatable {
        case strike(String), toss(String), cheer, notice

        var id: String? {
            switch self {
            case .strike(let id), .toss(let id): id
            case .cheer, .notice: nil
            }
        }
    }

    private enum Step: Equatable { case rise, attend, hop(Spot), ready(String), write(String), grab(String), hold(String), fling(String), bounce(Double) }

    /// The pen's point, seen from the feet, with y pointing up. The rest of it stands below what it writes.
    private static let tip = CGPoint(x: -24, y: 42)
    /// Where it holds a ball, above its head.
    static let hold = CGPoint(x: 0, y: 66)
    static let holding = 0.5
    private static let crouch = 0.07

    private(set) var position: CGPoint
    /// How far it is off the paper.
    private(set) var height = 0.0
    private var jobs: [Job] = []
    private var job: Job?
    private var steps: [Step] = []
    private var step: Step?
    private var clock = 0.0
    /// True the first time a step is performed.
    private var isNew = false
    private var start: CGPoint
    private var spot: Spot? = .home
    private var smile = 0.0
    private var blink: Double?

    private var squash = Spring(1, response: 0.24, damping: 0.42)
    private var lean = Spring(0, response: 0.25, damping: 0.8)
    private var leftX = Spring(-12.5, response: 0.17, damping: 0.8), leftY = Spring(10, response: 0.17, damping: 0.8)
    private var rightX = Spring(12.5, response: 0.17, damping: 0.8), rightY = Spring(10, response: 0.17, damping: 0.8)
    private var pen = Spring(0, response: 0.16)
    private var gazeX = Spring(0, response: 0.22), gazeY = Spring(0, response: 0.22)
    private var lids = Spring(1, response: 0.3)
    private var wag = Spring(0, response: 0.9, damping: 0.22)
    /// 0 stands, 1 lies.
    private var lie = Spring(1, response: 0.5)
    /// How far it has lifted its head while it lies.
    private var perk = Spring(0.35, response: 0.45)
    private var breath = Spring(0, response: 1.3, damping: 0.6)
    private var ear = Spring(0, response: 0.16, damping: 0.3)

    /// Where the user's pointer is. Nil looks straight ahead.
    var pointer: CGPoint?
    var isAsleep = false

    init(home: CGPoint, isStanding: Bool = false) {
        position = home
        if isStanding { lie.jump(to: 0) }
        start = home
        squash.precision = 0.003
        lean.precision = 0.002
        for path in [\Performer.pen, \.gazeX, \.gazeY, \.lids, \.wag, \.lie, \.perk, \.breath, \.ear] { self[keyPath: path].precision = 0.01 }
    }

    private static var springs: [WritableKeyPath<Performer, Spring>] {
        [\.squash, \.lean, \.leftX, \.leftY, \.rightX, \.rightY, \.pen, \.gazeX, \.gazeY, \.lids, \.wag,
         \.lie, \.perk, \.breath, \.ear]
    }

    var isLying: Bool { lie.value > 0.5 }
    var isIdle: Bool { step == nil && steps.isEmpty && jobs.isEmpty && spot == .home }
    var isAtRest: Bool {
        isIdle && smile <= 0 && blink == nil && Self.springs.allSatisfy { self[keyPath: $0].isAtRest }
    }

    // MARK: What it is asked to do

    mutating func strike(_ id: String) { jobs.append(.strike(id)) }

    mutating func toss(_ id: String) {
        // Too late to cross it out first: the line goes as it is.
        jobs.append(.toss(id))
    }

    /// The note is empty.
    mutating func cheer() { if !jobs.contains(.cheer) { jobs.append(.cheer) } }

    /// Something new is waiting. Not worth stopping work for.
    mutating func notice() { if isIdle { jobs.append(.notice) } }

    mutating func pet() {
        smile = 1.1
        if isIdle {
            squash.velocity -= 2.2
            wag.velocity += 9
            ear.velocity += 14
        }
    }

    mutating func startBlinking() { if blink == nil, !isAsleep { blink = 0 } }

    /// A swing of the tail, a twitch of an ear and a deep breath, so that it looks alive while it rests.
    mutating func stir() {
        guard isIdle, !isAsleep else { return }
        wag.velocity += 7
        ear.velocity += 16
        breath.velocity += 5
    }

    /// The user took the approval back. A hop is finished first, because nothing can turn around in the air.
    mutating func cancel(_ id: String) {
        jobs.removeAll { $0.id == id }
        guard job?.id == id else { return }
        steps = []
        if case .hop = step {} else { step = nil }
        job = nil
    }

    /// Skips to the end of everything, because the rows are about to be covered or gone.
    mutating func finishAll() -> [Event] {
        let events = ([job].compactMap(\.self) + jobs).flatMap(Self.ending)
        jobs = []
        job = nil
        steps = []
        if case .hop = step {} else { step = nil }
        return events
    }

    /// Back at its place at once, for a note that was hidden.
    mutating func reset(to home: CGPoint) {
        position = home
        start = home
        spot = .home
        step = nil
        steps = []
        jobs = []
        job = nil
        height = 0
        smile = 0
        blink = nil
        rest()
        for path in Self.springs { self[keyPath: path].jump(to: self[keyPath: path].target) }
    }

    /// The note has moved under it while it sat still.
    mutating func settle(at home: CGPoint) { if isIdle { position = home } }

    private static func ending(of job: Job) -> [Event] {
        switch job {
        case .strike(let id): [.ink(id, 1), .struck(id)]
        case .toss(let id): [.torn(id), .thrown(id)]
        case .cheer, .notice: []
        }
    }

    // MARK: Moving

    mutating func step(_ time: Double, in scene: Scene) -> [Event] {
        var events: [Event] = []
        // With more to do, it hurries, except while the ball is being crumpled.
        if case .hold = step { clock += time } else { clock += time * (jobs.isEmpty ? 1 : 1.5) }
        smile = max(0, smile - time)
        if step == nil { begin(scene, &events) }
        if let step {
            perform(step, scene, &events)
            isNew = false
        } else if spot == .home { position = scene.home }
        look(scene)
        if let since = blink { blink = since + time > 0.17 ? nil : since + time }
        lids.target = isAsleep && isIdle && smile <= 0 ? 0 : 1
        for path in Self.springs { self[keyPath: path].step(time) }
        return events
    }

    private mutating func begin(_ scene: Scene, _ events: inout [Event]) {
        while steps.isEmpty, !jobs.isEmpty {
            let next = jobs.removeFirst()
            job = next
            switch next {
            case .strike(let id):
                if scene.lines(id)?.isEmpty == false { steps = risen + [.hop(.title(id)), .ready(id), .write(id)] }
            case .toss(let id):
                if scene.row(id) != nil { steps = risen + [.hop(.row(id)), .grab(id), .hold(id), .fling(id)] }
            case .cheer: steps = (spot == .home ? risen : [.hop(.home)]) + [.bounce(14), .bounce(14), .bounce(9)]
            case .notice: steps = [.attend]
            }
            if steps.isEmpty { events += Self.ending(of: next) }
        }
        if steps.isEmpty {
            job = nil
            rest()
            guard spot != .home else { return }
            steps = [.hop(.home)]
        }
        step = steps.removeFirst()
        isNew = true
        clock = 0
        start = position
    }

    /// It gets up before it leaves its place.
    private var risen: [Step] { spot == .home && lie.value > 0 ? [.rise] : [] }

    /// Its hands by its sides. At home it lies down.
    private mutating func rest() {
        if spot == .home {
            lie.response = 0.5
            lie.target = 1
        }
        perk.target = isAsleep ? 0 : smile > 0 || pointer != nil ? 1 : 0.35
        reach((-12.5, 10), (12.5, 10))
        squash.target = 1
        lean.target = 0
        pen.target = 0
    }

    private mutating func reach(_ left: (Double, Double), _ right: (Double, Double)) {
        (leftX.target, leftY.target, rightX.target, rightY.target) = (left.0, left.1, right.0, right.1)
    }

    private func place(of spot: Spot, _ scene: Scene) -> CGPoint? {
        switch spot {
        case .home: scene.home
        case .title(let id):
            scene.lines(id)?.first.map { CGPoint(x: $0.minX - 4 - Self.tip.x, y: $0.midY + 1.5 + Self.tip.y) }
        case .row(let id): scene.row(id).map { CGPoint(x: $0.midX + 38, y: $0.maxY - 2) }
        }
    }

    private mutating func perform(_ now: Step, _ scene: Scene, _ events: inout [Event]) {
        switch now {
        case .rise:
            lie.response = 0.26
            lie.target = 0
            reach((-14, 14), (14, 14))
            if lie.value < 0.03 { step = nil }

        case .attend:
            // It lifts its head and pricks up its ears, but does not get up for this.
            if isNew {
                ear.velocity += 16
                wag.velocity += 9
            }
            perk.target = 1
            if clock >= 1.1 || !jobs.isEmpty { step = nil }

        case .hop(let to):
            // The place is looked up each time, because rows move. One that is gone keeps its last place.
            let end = place(of: to, scene) ?? position
            let far = hypot(end.x - start.x, end.y - start.y)
            if far < 1 { return arrive(at: to, end) }
            if clock < Self.crouch { squash.target = 0.84; return }
            let flight = 0.28 + min(0.24, far / 900)
            let part = min(1, (clock - Self.crouch) / flight)
            position = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            height = min(44, 18 + far * 0.10) * 4 * part * (1 - part)
            squash.target = 1.07
            lean.target = max(-0.16, min(0.16, (end.x - start.x) * 0.0016)) * (1 - part)
            if case .title = to {
                pen.target = 1
                reach((-19, 33), (13, 14))
            } else {
                pen.target = 0
                reach((-15, 24), (15, 24))
            }
            if part == 1 {
                squash.velocity = pen.target == 1 ? -2.5 : -5.5
                events.append(.landed)
                arrive(at: to, end)
            }

        case .ready(let id):
            if let line = scene.lines(id)?.first { hold(at: line, 0) }
            if clock >= 0.09 {
                events.append(.penDown)
                step = nil
            }

        case .write(let id):
            guard let lines = scene.lines(id), !lines.isEmpty else {
                events += Self.ending(of: .strike(id))
                step = nil
                return
            }
            let (line, along, ink, isOver) = Self.stroke(lines, at: clock)
            hold(at: lines[line], along)
            rightY.target = 13 + 3 * sin(clock * 26)
            events.append(.ink(id, ink))
            if isOver {
                events.append(.struck(id))
                step = nil
            }

        case .grab(let id):
            reach((-9, 3), (9, 3))
            squash.target = 0.86
            if clock >= 0.13 {
                events.append(.torn(id))
                step = nil
            }

        case .hold:
            reach((-15, 47), (15, 47))
            squash.target = 1.03
            if clock >= Self.holding { step = nil }

        case .fling(let id):
            if isNew {
                events.append(.thrown(id))
                reach((-19, 30), (19, 30))
                squash.velocity += 3
                smile = 0.7
            }
            squash.target = 1
            if clock >= 0.16 { step = nil }

        case .bounce(let high):
            smile = max(smile, 0.6)
            reach((-15, 47), (15, 47))
            let part = min(1, clock / (0.20 + high * 0.012))
            height = high * 4 * part * (1 - part)
            position = scene.home
            if part == 1 {
                squash.velocity = -4
                if high > 10, steps.count == 2 { events.append(.cheered) }
                step = nil
            }
        }
    }

    private mutating func arrive(at spot: Spot, _ place: CGPoint) {
        position = place
        height = 0
        lean.target = 0
        squash.target = 1
        self.spot = spot
        step = nil
    }

    /// Stands so that its pen is on this place of the line.
    private mutating func hold(at line: CGRect, _ along: Double) {
        // Its pen moves with it while it springs back from landing.
        let tall = squash.value
        position = CGPoint(x: line.minX - 4 + along - Self.tip.x / tall.squareRoot(), y: line.midY + 1.5 + Self.tip.y * tall)
    }

    /// Where the pen is after some time: the line, how far along it, how much of all lines is crossed out, and whether
    /// it is done. It has to agree with how `InkStrike` draws.
    static func stroke(_ lines: [CGRect], at time: Double) -> (line: Int, along: Double, ink: Double, isOver: Bool) {
        let lengths = lines.map { $0.width + 8 }
        let total = lengths.reduce(0, +)
        var time = time, done = 0.0
        for (index, length) in lengths.enumerated() {
            let writing = max(0.16, length / 560)
            if time < writing {
                let part = time / writing, eased = part * part * (3 - 2 * part)
                return (index, length * eased, (done + length * eased) / total, false)
            }
            time -= writing
            done += length
            guard index + 1 < lengths.count else { break }
            if time < 0.11 {
                // The pen goes back to the start of the next line.
                let part = time / 0.11
                let from = lines[index].minX + length, next = lines[index + 1].minX
                return part < 0.5 ? (index, length + (next - from) * part, done / total, false)
                    : (index + 1, (from - next) * (1 - part), done / total, false)
            }
            time -= 0.11
        }
        return (lengths.count - 1, lengths.last ?? 0, 1, true)
    }

    private mutating func look(_ scene: Scene) {
        var target = CGPoint.zero
        switch step {
        case .write: target = CGPoint(x: -0.9, y: 0.7)
        case .hold: target = CGPoint(x: 0, y: 1)
        case .grab: target = CGPoint(x: 0, y: -1)
        case .hop(let spot):
            if let end = place(of: spot, scene) { target = CGPoint(x: (end.x - position.x) / 60, y: (position.y - end.y) / 60) }
        default:
            if let pointer { target = CGPoint(x: (pointer.x - position.x) / 70, y: (position.y - 30 - pointer.y) / 70) }
        }
        let far = max(1, hypot(target.x, target.y))
        gazeX.target = target.x / far
        gazeY.target = target.y / far
    }

    // MARK: How it looks

    /// Drawn in a view of this size, with its feet at `feet`.
    func plush(_ look: Look, view: CGSize, feet: CGPoint, scale: CGFloat) -> Plush {
        var plush = Plush()
        plush.fur = look.fur.vector
        // Its pen is the note's pen. What it wears matches the pin.
        plush.cloth = look.pin.vector
        plush.inkwell = look.penTint.vector
        plush.view = SIMD2(Float(view.width), Float(view.height))
        plush.feet = SIMD2(Float(feet.x), Float(feet.y - height))
        plush.gaze = SIMD2(Float(gazeX.value), Float(gazeY.value))
        plush.left = SIMD2(Float(leftX.value), Float(leftY.value))
        plush.right = SIMD2(Float(rightX.value), Float(rightY.value))
        plush.tip = SIMD2(Float(Self.tip.x), Float(Self.tip.y))
        plush.scale = Float(scale)
        plush.squash = Float(max(0.7, min(1.25, squash.value)))
        plush.lean = Float(lean.value)
        let blinking = blink.map { abs($0 / 0.17 * 2 - 1) } ?? 1
        plush.open = Float(max(0, min(1, lids.value * blinking)))
        plush.happy = smile > 0 ? 1 : 0
        plush.pen = Float(max(0, min(1, pen.value)))
        plush.kind = look.creature.number
        plush.outfit = look.outfit.number
        plush.height = Float(height)
        plush.wag = Float(max(-4, min(4, wag.value)))
        plush.lie = Float(max(0, min(1, lie.value)))
        plush.perk = Float(max(0, min(1, perk.value)))
        plush.breath = Float(max(-0.5, min(1.5, breath.value)))
        plush.twitch = Float(max(-1, min(1, ear.value)))
        return plush
    }
}
