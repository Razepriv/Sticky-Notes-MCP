import SwiftUI

/// One month of the star chart.
struct StarMonth {
    let name: String
    /// The first letters of the weekdays, in the user's order.
    let weekdays: [String]
    /// Empty places before the first day.
    let offset: Int
    /// The key of each day, in order.
    let days: [String]
    let today: String
    var weeks: Int { (offset + days.count + 6) / 7 }

    init(_ date: Date, calendar: Calendar = .current) {
        let month = calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 0
        name = date.formatted(Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar,
                                              timeZone: calendar.timeZone).month(.wide))
        let first = calendar.firstWeekday - 1
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        weekdays = Array(symbols[first...] + symbols[..<first])
        offset = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        days = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
            .map { Self.key($0, calendar: calendar) }
        today = Self.key(date, calendar: calendar)
    }

    /// For example "2026-12-24".
    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}

/// An embossed foil star, like the ones teachers hand out. The light on it follows the pointer.
struct FoilStar: View {
    /// Where the light is, seen from the star. Each part is from -1 to 1.
    var light = CGPoint(x: -0.5, y: -0.7)

    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height * 0.53)
            let outer = min(size.width, size.height) * 0.52
            let corners = (0..<10).map { index -> CGPoint in
                let angle = Double(index) * .pi / 5 - .pi / 2
                let radius = index.isMultiple(of: 2) ? outer : outer * 0.43
                return CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
            }
            var outline = Path()
            outline.addLines(corners)
            outline.closeSubpath()
            context.drawLayer { shadow in
                shadow.addFilter(.shadow(color: .black.opacity(0.35), radius: outer * 0.07, x: 0, y: outer * 0.06))
                shadow.fill(outline, with: .color(Color(red: 0.8, green: 0.6, blue: 0.1)))
            }
            // Every point has a ridge, so each of its two sides catches the light on its own.
            for index in 0..<10 {
                let next = corners[(index + 1) % 10]
                var facet = Path()
                facet.addLines([middle, corners[index], next])
                facet.closeSubpath()
                let tip = (Double(index.isMultiple(of: 2) ? index : index + 1) * .pi / 5) - .pi / 2
                let side = index.isMultiple(of: 2) ? 1.0 : -1.0
                let normal = CGPoint(x: cos(tip + side * .pi / 2), y: sin(tip + side * .pi / 2))
                let lit = 0.5 + 0.5 * max(-1, min(1, normal.x * light.x + normal.y * light.y))
                let color = Color(hue: 0.105 + 0.035 * lit, saturation: 0.92 - 0.62 * pow(lit, 3), brightness: 0.62 + 0.38 * lit)
                context.fill(facet, with: .color(color))
                context.stroke(facet, with: .color(color), lineWidth: 0.4)
            }
            let glint = CGPoint(x: middle.x + light.x * outer * 0.35, y: middle.y + light.y * outer * 0.35)
            context.clip(to: outline)
            context.fill(Path(ellipseIn: CGRect(x: glint.x - outer, y: glint.y - outer, width: outer * 2, height: outer * 2)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(0.75), .white.opacity(0)]), center: glint,
                                               startRadius: 0, endRadius: outer * 0.55))
        }
        .accessibilityHidden(true)
    }
}

/// The page under the list: a star for each day the note was cleared. There is nothing to lose and no score for being
/// quick, because the note is for checking work, not for waving it through.
struct StarPage: View {
    let model: NoteModel
    @State private var light = CGPoint(x: -0.5, y: -0.7)
    @Environment(\.look) private var look

    private var month: StarMonth { StarMonth(model.date) }

    var body: some View {
        let month = month
        let stars = Set(model.settings.starDays)
        let count = month.days.count { stars.contains($0) }
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: month.name).font(look.hand(24)).foregroundStyle(look.ink)
            // Not a lazy grid, which leaves its last row out of a picture.
            VStack(spacing: 3) {
                HStack(spacing: 0) {
                    ForEach(Array(month.weekdays.enumerated()), id: \.offset) { _, letter in
                        Text(verbatim: letter).font(look.small(10)).foregroundStyle(look.faded).frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<month.weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { place in
                            cell(week * 7 + place - month.offset, in: month, stars: stars).frame(maxWidth: .infinity).frame(height: 27)
                        }
                    }
                }
            }
            Text(verbatim: count == 0 ? "Clear the note to get today's star."
                 : count == 1 ? "1 star this month" : "\(count) stars this month")
                .font(look.hand(15)).foregroundStyle(look.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 34, trailing: 14))
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard case .active(let point) = phase else { return }
            light = CGPoint(x: point.x / Style.width * 2 - 1, y: point.y / 120 - 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Star chart for \(month.name). \(count == 1 ? "1 star" : "\(count) stars")."
            + " You get one for each day you clear the note."))
    }

    /// A day, or an empty place before the first or after the last.
    @ViewBuilder private func cell(_ index: Int, in month: StarMonth, stars: Set<String>) -> some View {
        if month.days.indices.contains(index) {
            let day = month.days[index]
            ZStack {
                Text(verbatim: "\(index + 1)").font(look.hand(14))
                    .foregroundStyle(day <= month.today ? look.ink : look.faded.opacity(0.65))
                if stars.contains(day) {
                    FoilStar(light: light).frame(width: 27, height: 27)
                        .rotationEffect(.degrees(Double(index * 37 % 25) - 12))
                } else if day == month.today {
                    InkCircle().stroke(look.stroke, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                        .frame(width: 25, height: 23)
                }
            }
        } else {
            Color.clear
        }
    }
}
