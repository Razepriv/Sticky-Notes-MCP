import SwiftUI
import TodoCore

/// The mini dialog. Everything in it came from an agent, so it is shown as plain text.
struct DetailView: View {
    let model: NoteModel
    let item: Item
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.title).font(Style.hand(19)).fixedSize(horizontal: false, vertical: true)
            if let question = item.extraQuestion { block(question) }
            if let details = item.details { block(details) }
            if let prompt = item.prompt {
                block(prompt, title: "Prompt")
                Button("Copy prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                }
            }
            if let link = item.link {
                block(link, size: 11, height: 161)
                Button(link.hasPrefix("/") ? "Show file" : "Open link") { model.openLink(item) }
            }
            VStack(alignment: .leading, spacing: 2) {
                if let whom = item.whom { Text(verbatim: "For \(whom)").font(Style.small(12.5)).foregroundStyle(look.ink) }
                Text(verbatim: item.origin)
                Text(verbatim: item.folder).lineLimit(2).truncationMode(.middle)
            }
            .font(Style.small(11))
            .foregroundStyle(look.faded)
            HStack {
                Button("Open chat") { model.openChat(item) }
                if item.agent == .claude, item.chat != nil { Button("Open in terminal") { model.openInTerminal(item) } }
                Spacer()
                if item.kind == .permission {
                    Button("Dismiss") { model.dismiss(item) }.help("Takes this off the note without answering it")
                } else if model.approvals[item.id] != nil {
                    Button("Undo") { model.undo(item) }
                } else if item.state == .open {
                    Button("Approve") { model.approve(item) }
                }
            }
        }
        .buttonStyle(PaperButton())
        .font(Style.small(12.5))
        .foregroundStyle(look.ink)
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background { PaperBackground(look: look) }
        .environment(\.colorScheme, .light)
    }

    /// Long text scrolls. Short text takes only the room it needs. The height cuts through a line,
    /// so there is a sign that more follows: 172 points is about 11.5 lines at size 12, 161 about 11.5 at size 11.
    private func block(_ text: String, title: String? = nil, size: CGFloat = 12.5, height: CGFloat = 172) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title { Text(verbatim: title).font(Style.small(11)).foregroundStyle(look.faded) }
            ViewThatFits(in: .vertical) {
                plain(text, size: size)
                ScrollView { plain(text, size: size) }.scrollIndicatorsFlash(onAppear: true)
            }
            .frame(maxHeight: height)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: text).font(Style.small(size)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
