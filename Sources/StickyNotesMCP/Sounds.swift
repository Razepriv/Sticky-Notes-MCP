import AppKit

/// Short sounds, made with arithmetic instead of recordings.
enum Sound: String, CaseIterable, Sendable {
    case tick, pen, crumple, whoosh, bounce, page, pin, hop, arrive, star, pet

    static let rate = 44_100.0

    /// How loud it is next to the others.
    private var level: Double {
        switch self {
        case .hop: 0.16
        case .bounce: 0.30
        case .pen, .tick: 0.34
        case .page, .whoosh: 0.40
        case .crumple, .pin, .pet: 0.46
        case .arrive, .star: 0.50
        }
    }

    /// From -1 to 1. The same sound with another seed is a little different, as real ones are.
    func samples(seed: UInt64) -> [Double] {
        var noise = Noise(state: seed &* 0x9E37_79B9_7F4A_7C15 | 1)
        var sound: [Double]
        switch self {
        case .tick:
            sound = Self.make(0.10) { t, _ in Self.swell(t, 0.004, 0.09) * noise.next() }
            sound = Self.band(sound, 2_600, 6_500)
        case .pen:
            // A ballpoint over paper: a hiss that catches on the fibres.
            var grip = 0.5
            sound = Self.make(0.42) { t, _ in
                if noise.next() > 0.985 { grip = 0.45 + 0.55 * abs(noise.next()) }
                return Self.swell(t, 0.03, 0.42) * grip * noise.next()
            }
            sound = Self.band(sound, 1_700, 5_200)
        case .crumple:
            // Many small cracks, close together at first.
            sound = [Double](repeating: 0, count: Int(0.55 * Self.rate))
            var at = 0.0
            while at < 0.46 {
                let start = Int(at * Self.rate), length = Int((0.003 + 0.014 * abs(noise.next())) * Self.rate)
                let strength = pow(abs(noise.next()), 1.6) * (1 - at)
                for index in 0..<length where start + index < sound.count {
                    sound[start + index] += strength * noise.next() * exp(-5 * Double(index) / Double(length))
                }
                at += 0.0022 + 0.011 * abs(noise.next()) * (0.5 + at)
            }
            sound = Self.band(sound, 900, 7_000)
        case .whoosh:
            sound = Self.make(0.30) { t, _ in pow(sin(.pi * min(1, t / 0.30)), 2) * noise.next() }
            sound = Self.band(sound, 350, 1_500)
        case .bounce:
            let thud = Self.make(0.14) { t, _ in sin(2 * .pi * (150 - 260 * t) * t) * exp(-t * 42) * 0.8 }
            let rustle = Self.band(Self.make(0.14) { t, _ in noise.next() * exp(-t * 55) }, 800, 5_000)
            sound = zip(thud, rustle).map { $0 + $1 * 0.7 }
        case .page:
            sound = Self.make(0.46) { t, _ in
                let part = min(1, t / 0.46)
                return (pow(sin(.pi * part), 1.5) * 0.7 + (part > 0.72 && part < 0.80 ? 0.6 : 0)) * noise.next()
            }
            sound = Self.band(sound, 700, 4_200)
        case .pin:
            let knock = Self.make(0.12) { t, _ in sin(2 * .pi * 310 * t) * exp(-t * 60) + 0.5 * sin(2 * .pi * 1_240 * t) * exp(-t * 120) }
            let click = Self.band(Self.make(0.12) { t, _ in noise.next() * exp(-t * 300) }, 1_500, 8_000)
            sound = zip(knock, click).map { $0 + $1 }
        case .hop:
            sound = Self.make(0.10) { t, _ in sin(2 * .pi * (210 + 900 * t) * t) * Self.swell(t, 0.01, 0.10) }
        case .arrive:
            sound = Self.chime([(0, 783.99), (0.11, 1_046.50)], length: 0.75)
        case .star:
            sound = Self.chime([(0, 783.99), (0.08, 987.77), (0.16, 1_174.66), (0.26, 1_567.98)], length: 1.3)
        case .pet:
            // A purr: low, and beating about 24 times a second.
            sound = Self.make(0.75) { t, _ in
                let beat = 0.55 + 0.45 * sin(2 * .pi * 24 * t)
                return Self.swell(t, 0.09, 0.75) * beat * (sin(2 * .pi * 92 * t) + 0.45 * sin(2 * .pi * 184 * t) + 0.22 * noise.next())
            }
            sound = Self.band(sound, 70, 900)
        }
        let loudest = sound.reduce(0) { max($0, abs($1)) }
        guard loudest > 0 else { return sound }
        // It fades at both ends, so it neither starts nor stops with a click.
        let edge = 90
        return sound.enumerated().map { index, value in
            value / loudest * level * min(1, Double(min(index, sound.count - 1 - index)) / Double(edge))
        }
    }

    private static func make(_ length: Double, _ value: (Double, Int) -> Double) -> [Double] {
        (0..<Int(length * rate)).map { value(Double($0) / rate, $0) }
    }

    /// Rises quickly and dies away by the end.
    private static func swell(_ t: Double, _ rise: Double, _ length: Double) -> Double {
        min(1, t / rise) * pow(max(0, 1 - t / length), 1.4)
    }

    /// Small bells.
    private static func chime(_ notes: [(start: Double, pitch: Double)], length: Double) -> [Double] {
        make(length) { t, _ in
            notes.reduce(0) { sum, note in
                let since = t - note.start
                guard since > 0 else { return sum }
                let rise = min(1, since / 0.004)
                return sum + rise * (sin(2 * .pi * note.pitch * since) * exp(-since * 5.5)
                    + 0.35 * sin(2 * .pi * note.pitch * 2.76 * since) * exp(-since * 13)
                    + 0.18 * sin(2 * .pi * note.pitch * 5.4 * since) * exp(-since * 26))
            }
        }
    }

    /// Keeps what lies between two pitches.
    private static func band(_ sound: [Double], _ low: Double, _ high: Double) -> [Double] {
        let up = 1 - exp(-2 * .pi * high / rate), down = 1 - exp(-2 * .pi * low / rate)
        var a = 0.0, b = 0.0, c = 0.0, d = 0.0
        return sound.map { value in
            a += up * (value - a)
            b += up * (a - b)
            c += down * (b - c)
            d += down * (b - c - d)
            return b - c - d
        }
    }

    private struct Noise {
        var state: UInt64
        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 52) - 1
        }
    }

    /// A sound file in memory: one channel, 16 bits.
    static func wave(_ samples: [Double]) -> Data {
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let size = UInt32(samples.count * 2)
        add("RIFF"); add(36 + size); add("WAVE")
        add("fmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate) * 2); add(UInt16(2)); add(UInt16(16))
        add("data"); add(size)
        for value in samples { add(Int16(max(-1, min(1, value)) * 32_767)) }
        return data
    }
}

/// Plays them, if the user wants sound.
@MainActor
final class Player {
    private let settings: Settings
    /// A few of each, made the first time they are needed, so that the same sound twice in a row is not identical.
    private var made: [Sound: [NSSound]] = [:]
    private var next = 0

    init(settings: Settings) { self.settings = settings }

    func play(_ sound: Sound) {
        guard settings.hasSound, settings.volume > 0 else { return }
        let ready = made[sound] ?? (1...3).compactMap { NSSound(data: Sound.wave(sound.samples(seed: UInt64($0)))) }
        made[sound] = ready
        guard !ready.isEmpty else { return }
        next += 1
        let player = ready[next % ready.count]
        player.stop()
        player.volume = Float(settings.volume)
        player.play()
    }
}
