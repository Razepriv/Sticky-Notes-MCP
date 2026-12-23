import SwiftUI
import TodoCore

/// The mini dialog. Everything in it came from an agent, so it is shown as plain text.
struct DetailView: View {
    let model: NoteModel
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.title).font(Style.font(14)).fixedSize(horizontal: false, vertical: true)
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
                Text(verbatim: item.origin)
                Text(verbatim: item.folder).lineLimit(2).truncationMode(.middle)
            }
            .font(Style.font(11))
            .foregroundStyle(Style.faded)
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
        .font(Style.font(12))
        .foregroundStyle(Style.ink)
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(Style.paper)
        .environment(\.colorScheme, .light)
    }

    /// Long text scrolls. Short text takes only the room it needs. The height cuts through a line,
    /// so there is a sign that more follows: 172 points is about 11.5 lines at size 12, 161 about 11.5 at size 11.
    private func block(_ text: String, title: String? = nil, size: CGFloat = 12, height: CGFloat = 172) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title { Text(verbatim: title).font(Style.font(11)).foregroundStyle(Style.faded) }
            ViewThatFits(in: .vertical) {
                plain(text, size: size)
                ScrollView { plain(text, size: size) }.scrollIndicatorsFlash(onAppear: true)
            }
            .frame(maxHeight: height)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: text).font(Style.font(size)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
