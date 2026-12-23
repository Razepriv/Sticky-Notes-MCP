import SwiftUI
import TodoCore

/// Classic Mac Stickies. The colors are the same in light and dark mode.
enum Style {
    static let paper = Color(hex: 0xFEF49C)
    static let bar = Color(hex: 0xF7E15A)
    static let border = Color(hex: 0xC9B53A)
    static let ink = Color(hex: 0x412402)
    static let faded = Color(hex: 0x633806)
    static let width: CGFloat = 240

    /// Uses the system font by itself if Geneva is missing.
    static func font(_ size: CGFloat) -> Font { .custom("Geneva", fixedSize: size) }
}

private extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Item {
    var status: String {
        if state == .continuing { return "Working…" }
        if let marker { return marker }
        return switch kind {
        case .permission: toolName == "AskUserQuestion" ? "needs your answer" : "needs permission"
        case .question: "needs your yes"
        case .review: "ready to review"
        case .todo: "to do"
        }
    }

    /// The question, if it says more than the title. Spaces at its ends do not count.
    var extraQuestion: String? {
        guard let question else { return nil }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == title ? nil : trimmed
    }

    /// The agent and chat, for example "Claude, Landing page".
    var origin: String { [agent.name, chatName].compactMap(\.self).joined(separator: ", ") }

    /// Whether the dialog has something the row does not. A request's dialog is where it can be dismissed.
    var hasMore: Bool { kind == .permission || question != nil || details != nil || prompt != nil || link != nil }
}

/// A button that looks like ink on paper.
struct PaperButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Style.font(11))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(configuration.isPressed ? Style.border : Style.bar)
            .border(Style.faded)
            .contentShape(Rectangle())
    }
}

extension NoteModel {
    /// What VoiceOver reads for a row. A question that approving sends is read too, word for word.
    func rowLabel(_ item: Item) -> String {
        var label = "\(item.title)."
        if willContinue(item), let question = item.extraQuestion, !question.isEmpty {
            // VoiceOver needs a pause before the next part of the row, so the question gets a full stop.
            let ended = [".", "?", "!", "…"].contains { question.hasSuffix($0) }
            label += " \(ended ? question : question + ".")"
        }
        label += " \(item.origin), \(item.status)"
        return approvals[item.id] == nil ? label : "Approved. \(label)"
    }

    /// The box is an undo once the item is approved.
    func boxLabel(_ item: Item) -> String {
        if approvals[item.id] != nil { return "Undo approving \(item.title)" }
        return willContinue(item) ? "Approve \(item.title), and tell \(item.agent.name) to go ahead" : "Approve \(item.title)"
    }
}
