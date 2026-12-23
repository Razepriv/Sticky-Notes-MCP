import SwiftUI
import TodoCore

/// The mini dialog. Everything in it came from an agent, so it is shown as plain text.
struct DetailView: View {
    let model: NoteModel
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.title).font(Style.font(14)).fixedSize(horizontal: false, vertical: true)
            if let question = item.question, question != item.title {
                Text(verbatim: question).fixedSize(horizontal: false, vertical: true)
            }
            if let details = item.details { block(details) }
            if let prompt = item.prompt {
                block(prompt, title: "Prompt")
                Button("Copy prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                }
            }
            if let link = item.link {
                Text(verbatim: link).font(Style.font(11)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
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

    /// Long text scrolls. Short text takes only the room it needs.
    private func block(_ text: String, title: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title { Text(verbatim: title).font(Style.font(11)).foregroundStyle(Style.faded) }
            ViewThatFits(in: .vertical) {
                plain(text)
                ScrollView { plain(text) }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ text: String) -> some View {
        Text(verbatim: text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
