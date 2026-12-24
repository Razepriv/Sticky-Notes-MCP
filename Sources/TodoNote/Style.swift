import SwiftUI
import TodoCore

/// The note's sizes and handwriting. Its colors are in `Look`, and are the same in light and dark mode.
enum Style {
    static let width: CGFloat = 252
    /// Room around the paper for its shadow, the pin, the flags, a little swing, and the creature on its top edge.
    static let margins = EdgeInsets(top: 80, leading: 24, bottom: 30, trailing: 24)
    /// From the end of a row to the end of its flag, which sticks out 9 points from the paper.
    static let flagReach: CGFloat = 23
    /// How much of the screen above the paper the creature needs.
    static let headroom: CGFloat = 54
    static let listHeight: CGFloat = 560

    /// Handwriting. Uses the system font by itself if it is missing.
    static func hand(_ size: CGFloat) -> Font { .custom("BradleyHandITCTT-Bold", fixedSize: size) }
    /// For small or long text, which has to be easy to read.
    static func small(_ size: CGFloat) -> Font { .custom("Noteworthy-Light", fixedSize: size) }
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

/// A word with a pen line around it.
struct PaperButton: ButtonStyle {
    @Environment(\.look) private var look

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Style.hand(13))
            .foregroundStyle(look.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(configuration.isPressed ? 0.1 : 0.38), in: Capsule())
            .overlay { Capsule().stroke(look.stroke.opacity(0.75), lineWidth: 1.2) }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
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
        if let whom = item.whom { label += " For \(whom)." }
        if let place = item.place { label += " \(place)." }
        label += " \(item.agent.name), \(item.status)"
        return isCrossedOut(item) ? "Approved. \(label)" : label
    }

    /// The box is an undo once the item is approved.
    func boxLabel(_ item: Item) -> String {
        if approvals[item.id] != nil { return "Undo approving \(item.title)" }
        return willContinue(item) ? "Approve \(item.title), and tell \(item.agent.name) to go ahead" : "Approve \(item.title)"
    }
}
