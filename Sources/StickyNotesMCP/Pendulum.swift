import Foundation

/// The note as it hangs from its pin. The more is on it, the longer it is, and the slower and the less it swings.
struct Pendulum {
    /// What the note feels.
    enum Nudge {
        /// A new item lands on it.
        case landed
        /// An item is gone, and the rest moves up.
        case lightened
        /// A sheet was pulled off the pad.
        case turned

        /// How hard, as a part of the widest swing, and to which side the lower end goes: right is more than 0.
        /// The words are to the left of the pin, so what lands there turns the note to the right.
        var push: Double {
            switch self {
            case .landed: 0.6
            case .lightened: -0.45
            case .turned: -0.8
            }
        }
    }

    /// In radians.
    private(set) var angle = Spring(0, response: 0.62, damping: 0.30)

    /// The length of the note, in points.
    var length = 150.0 {
        // As with every pendulum, the time of a swing grows with the square root of the length.
        didSet { angle.response = 0.62 * (max(length, 60) / 220).squareRoot() }
    }

    /// The swing has to stay inside the margins of the window.
    var widest: Double { min(0.075, atan(17 / max(length, 1))) }

    init() { angle.precision = 0.0004 }

    /// Dragged at this speed, in points a second. The lower end comes after.
    mutating func drag(_ speed: Double) { angle.target = max(-widest, min(widest, -speed * 0.00009)) }

    mutating func letGo() { angle.target = 0 }

    mutating func knock(_ nudge: Nudge) {
        let frequency = 2 * Double.pi / angle.response
        // How fast it may go from where it is and still turn around in time.
        let room = (widest * widest - min(widest * widest, angle.value * angle.value)).squareRoot() * frequency
        angle.velocity = max(-room, min(room, angle.velocity + nudge.push * widest * frequency))
    }

    mutating func step(_ time: Double) { angle.step(time) }
}
