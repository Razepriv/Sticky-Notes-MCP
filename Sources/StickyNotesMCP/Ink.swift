import SwiftUI
import TodoCore

/// Numbers that look random but are the same each time for the same text, so a drawn box keeps its shape.
struct Wobble {
    private var state: UInt64

    init(_ text: String) {
        state = text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// From -1 to 1.
    mutating func next() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(state >> 40) / CGFloat(1 << 23) - 1
    }
}

/// A box drawn by hand in one go, so its ends do not quite meet.
struct InkBox: Shape {
    let seed: String

    func path(in rect: CGRect) -> Path {
        var wobble = Wobble(seed)
        func near(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x + wobble.next() * 0.9, y: rect.minY + rect.height * y + wobble.next() * 0.9)
        }
        let start = near(0.03, 0.05)
        var path = Path()
        path.move(to: start)
        for (corner, middle) in [((1.0, 0.0), (0.5, 0.0)), ((1.0, 1.0), (1.0, 0.5)), ((0.0, 1.0), (0.5, 1.0)), ((0.0, -0.10), (0.0, 0.5))] {
            path.addQuadCurve(to: near(corner.0, corner.1), control: near(middle.0, middle.1))
        }
        return path
    }
}

/// A quick tick that shoots out of its box.
struct InkTick: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.14, y: rect.minY + rect.height * 0.46))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + rect.height * 0.86),
                          control: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.minY + rect.height * 0.60))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 1.28, y: rect.minY - rect.height * 0.32),
                          control: CGPoint(x: rect.minX + rect.width * 0.70, y: rect.minY + rect.height * 0.16))
        return path
    }
}

/// A ring drawn around today's date.
struct InkCircle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for step in 0...40 {
            let angle = Double(step) / 40 * 2.12 * .pi - 2.2
            let grow = 1 + 0.10 * Double(step) / 40
            let point = CGPoint(x: rect.midX + cos(angle) * rect.width / 2 * grow, y: rect.midY + sin(angle) * rect.height / 2 * (2.04 - grow))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// Crosses out text with a pen, line by line, from left to right.
struct InkStrike: TextRenderer, Animatable {
    /// 0 is untouched, 1 is crossed out.
    var progress: Double
    let seed: String
    let pen: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var text = context
        text.opacity = 1 - 0.42 * max(0, min(1, progress))
        for line in layout { text.draw(line) }
        guard progress > 0 else { return }
        let lines = layout.map(\.typographicBounds.rect)
        var left = lines.reduce(0) { $0 + $1.width + 8 } * progress
        var wobble = Wobble(seed)
        for line in lines where left > 0 {
            let length = min(left, line.width + 8)
            left -= line.width + 8
            let tilt = wobble.next() * 1.2, bow = wobble.next() * 1.8
            let y = line.midY + 1.5
            var stroke = Path()
            stroke.move(to: CGPoint(x: line.minX - 4, y: y + tilt))
            for step in 1...12 {
                let part = Double(step) / 12
                stroke.addLine(to: CGPoint(x: line.minX - 4 + length * part, y: y + tilt * (1 - 2 * part) + bow * sin(part * .pi)))
            }
            context.stroke(stroke, with: .color(pen), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A film flag stuck to the edge of the paper. Its color says what the item needs, and so do the words on the row.
struct PageFlag: View {
    let kind: Kind

    private var color: Color? {
        switch kind {
        case .permission: Color(red: 0.84, green: 0.30, blue: 0.30)
        case .question: Color(red: 0.24, green: 0.48, blue: 0.78)
        case .review: Color(red: 0.27, green: 0.60, blue: 0.42)
        case .todo: nil
        }
    }

    var body: some View {
        if let color {
            UnevenRoundedRectangle(topLeadingRadius: 0.5, bottomLeadingRadius: 0.5, bottomTrailingRadius: 2.5, topTrailingRadius: 2.5)
                .fill(LinearGradient(colors: [color.opacity(0.62), color.opacity(0.82), color.opacity(0.88)], startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .top) { Color.white.opacity(0.28).frame(height: 0.5).padding(.trailing, 2) }
                .frame(width: 21, height: 13)
                .shadow(color: .black.opacity(0.16), radius: 1.6, x: 0.3, y: 1)
                .accessibilityHidden(true)
        }
    }
}
