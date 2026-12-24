import SwiftUI

/// A color that can be saved and handed to the GPU. Each part is from 0 to 1, in sRGB.
struct Tint: Codable, Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let black = Tint(hex: 0x000000)
    static let white = Tint(hex: 0xFFFFFF)

    init(red: Double, green: Double, blue: Double) {
        func part(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
        (self.red, self.green, self.blue) = (part(red), part(green), part(blue))
    }

    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(red: values.decode(Double.self, forKey: .red), green: values.decode(Double.self, forKey: .green),
                      blue: values.decode(Double.self, forKey: .blue))
    }

    /// Nil for a color that has no place in sRGB, such as a pattern.
    init?(_ color: Color) {
        guard let color = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var vector: SIMD4<Float> { SIMD4(Float(red), Float(green), Float(blue), 0) }

    func mixed(with other: Tint, _ part: Double) -> Tint {
        Tint(red: red + (other.red - red) * part, green: green + (other.green - green) * part, blue: blue + (other.blue - blue) * part)
    }

    /// How bright it looks, by the formula of the web's accessibility rules.
    var brightness: Double {
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// From 1, the same, to 21, black on white.
    func contrast(with other: Tint) -> Double {
        let (light, dark) = (max(brightness, other.brightness), min(brightness, other.brightness))
        return (light + 0.05) / (dark + 0.05)
    }

    /// The same color, made darker or lighter until it can be read on this paper.
    func readable(on paper: Tint, contrast wanted: Double) -> Tint {
        let end = Tint.black.contrast(with: paper) >= Tint.white.contrast(with: paper) ? Tint.black : .white
        return (0...20).lazy.map { mixed(with: end, Double($0) / 20) }.first { $0.contrast(with: paper) >= wanted } ?? end
    }
}

enum Ruling: String, CaseIterable, Codable, Sendable {
    case plain, ruled, grid, dotted

    var title: String { rawValue.capitalized }
    /// The number the shader knows it by.
    var number: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

enum Creature: String, CaseIterable, Codable, Sendable {
    case none, cat, bunny, bear, frog, dragon

    var title: String { self == .none ? "Nobody" : rawValue.capitalized }
    var number: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }

    /// The color it comes in.
    var fur: Tint {
        switch self {
        case .none, .cat: Tint(hex: 0xE8964A)
        case .bunny: Tint(hex: 0xE9E1DA)
        case .bear: Tint(hex: 0x9A6540)
        case .frog: Tint(hex: 0x74B84A)
        case .dragon: Tint(hex: 0x8A6BD1)
        }
    }
}

enum Outfit: String, CaseIterable, Codable, Sendable {
    case none, partyHat, bowTie, scarf

    var title: String {
        switch self {
        case .none: "Nothing"
        case .partyHat: "Party hat"
        case .bowTie: "Bow tie"
        case .scarf: "Scarf"
        }
    }
    var number: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// Everything about the note's looks that the user can choose.
struct Look: Codable, Equatable, Sendable {
    var paper = Tint(hex: 0xFEED87)
    var ruling = Ruling.plain
    var pin = Tint(hex: 0xCC0E0D)
    var pen = Tint(hex: 0x26307A)
    var creature = Creature.cat
    var fur = Creature.cat.fur
    var outfit = Outfit.none
    var name = "Biscuit"

    static let papers = [0xFEED87, 0xFFC4D3, 0xBFE1FB, 0xC6EFCB, 0xDCCDFB, 0xFFD2A3, 0xFAF7EF, 0xCDAE80, 0x2C3246].map(Tint.init(hex:))
    static let pins = [0xCC0E0D, 0x1F5FD6, 0x1E9E4A, 0xEDB20C, 0x7B3FC4, 0xF0F0F0, 0x25272D].map(Tint.init(hex:))
    static let pens = [0x26307A, 0x1E1E22, 0xB3202A, 0x1C6B3C, 0x5B2A8C].map(Tint.init(hex:))
    static let furs = [0xE8964A, 0xE9E1DA, 0x9A6540, 0x74B84A, 0x8A6BD1, 0x4F5560, 0xF2A0B8, 0x6FB4DE].map(Tint.init(hex:))
    static let longestName = 20

    init() {}

    /// A choice that cannot be read is left at its default, so one bad value does not lose the others.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ value: inout Value) {
            if let saved = try? values.decode(Value.self, forKey: key) { value = saved }
        }
        read(.paper, &paper)
        read(.ruling, &ruling)
        read(.pin, &pin)
        read(.pen, &pen)
        read(.creature, &creature)
        read(.fur, &fur)
        read(.outfit, &outfit)
        read(.name, &name)
        name = String(name.prefix(Self.longestName))
    }

    // What is written on the paper. Whatever the colors, the words can be read.

    var inkTint: Tint { pen.mixed(with: .black, 0.28).readable(on: paper, contrast: 7) }
    var fadedTint: Tint {
        let end = Tint.black.contrast(with: paper) >= Tint.white.contrast(with: paper) ? Tint.black : .white
        return end.mixed(with: paper, 0.36).readable(on: paper, contrast: 5.5)
    }
    var penTint: Tint { pen.readable(on: paper, contrast: 4.5) }

    var ink: Color { inkTint.color }
    /// The same pen, for its strokes.
    var stroke: Color { penTint.color }
    /// Pencil.
    var faded: Color { fadedTint.color }

    /// The height of a line on lined paper, which the rows keep to. Nil on plain paper.
    var lineHeight: CGFloat? { ruling == .plain ? nil : 22 }
}

private struct LookKey: EnvironmentKey {
    static let defaultValue = Look()
}

extension EnvironmentValues {
    var look: Look {
        get { self[LookKey.self] }
        set { self[LookKey.self] = newValue }
    }
}

/// Makes a row a whole number of lines high, so that every title sits on a line of the paper.
struct OnLines: Layout {
    let height: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let row = subviews.first else { return .zero }
        var size = row.sizeThatFits(proposal)
        if let height { size.height = (size.height / height - 0.02).rounded(.up) * height }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
