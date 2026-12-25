import Foundation

/// A value that follows its target like something on a spring. The target can change at any moment: the value keeps
/// the speed it has.
struct Spring {
    private(set) var value: Double
    var velocity = 0.0
    var target: Double
    /// Seconds to get about there.
    var response: Double
    /// 1 stops without going past the target. Lower swings.
    var damping: Double
    /// How close counts as there.
    var precision = 0.05

    init(_ value: Double, response: Double = 0.4, damping: Double = 1) {
        self.value = value
        target = value
        self.response = response
        self.damping = damping
    }

    var isAtRest: Bool { value == target && velocity == 0 }

    /// Goes there at once.
    mutating func jump(to value: Double) {
        self.value = value
        target = value
        velocity = 0
    }

    mutating func step(_ time: Double) {
        guard !isAtRest else { return }
        let frequency = 2 * Double.pi / response
        // Small steps, so that a slow frame cannot make it fly off.
        let steps = max(1, Int((min(time, 0.1) * 240).rounded(.up)))
        let dt = min(time, 0.1) / Double(steps)
        for _ in 0..<steps {
            velocity += (frequency * frequency * (target - value) - 2 * damping * frequency * velocity) * dt
            value += velocity * dt
        }
        if abs(value - target) < precision, abs(velocity) < precision * 10 { jump(to: target) }
    }

    /// Where something let go at this speed would come to a stop.
    static func landing(from value: Double, velocity: Double, deceleration: Double = 0.99) -> Double {
        value + velocity / 1000 * deceleration / (1 - deceleration)
    }
}
