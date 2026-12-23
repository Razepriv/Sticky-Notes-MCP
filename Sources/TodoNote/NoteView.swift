import SwiftUI
import TodoCore

struct NoteView: View {
    let model: NoteModel
    /// Rolling up and moving make no sense for a note that hangs from the menu bar.
    var isAttached: Bool { model.settings.place == .menuBar }
    var onResize: (CGSize) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            if isAttached || !model.settings.isRolledUp { content }
        }
        .frame(width: Style.width)
        .background(Style.paper)
        .border(Style.border)
        .font(Style.font(13))
        .foregroundStyle(Style.ink)
        .environment(\.colorScheme, .light)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
    }

    private var topBar: some View {
        HStack {
            Rectangle().fill(.clear).frame(width: 9, height: 9).border(Style.faded)
            Spacer()
            Text(verbatim: "\(model.waitingCount) waiting")
        }
        .font(Style.font(11))
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Style.bar)
        .overlay(alignment: .bottom) { Style.border.frame(height: 1) }
        .overlay { if !isAttached { DragHandle { model.settings.isRolledUp.toggle() } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Todo Note, \(model.waitingCount) waiting")
        .accessibilityActions {
            if !isAttached {
                Button(model.settings.isRolledUp ? "Unroll" : "Roll up") { model.settings.isRolledUp.toggle() }
            }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.items.isEmpty {
                Text(verbatim: "Nothing waiting.").foregroundStyle(Style.faded).padding(.vertical, 5)
            } else {
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }.scrollIndicatorsFlash(onAppear: true)
                }
                .frame(maxHeight: 560)
                .fixedSize(horizontal: false, vertical: true)
            }
            if model.items.count > NoteModel.shortList {
                Button(model.isExpanded ? "Show less" : "+\(model.hiddenCount) more") { model.isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .font(Style.font(11))
                    .foregroundStyle(Style.faded)
                    .padding(.top, 5)
            }
            if let notice = model.notice {
                Button { model.dismissNotice() } label: {
                    Text(verbatim: notice).font(Style.font(11)).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(5).background(Style.bar).border(Style.border).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Dismisses this message")
                .padding(.top, 6)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 10, trailing: 10))
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.shownItems, id: \.id) { ItemRow(model: model, item: $0) }
        }
    }
}

struct ItemRow: View {
    let model: NoteModel
    let item: Item

    private var isApproved: Bool { model.approvals[item.id] != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            box
            Button { model.open(item) } label: { text }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: model.rowLabel(item)))
                .accessibilityHint(item.kind == .todo ? "Shows details" : "Opens the chat")
            if isApproved {
                Button("Undo") { model.undo(item) }.buttonStyle(PaperButton()).accessibilityLabel(Text(verbatim: "Undo approving \(item.title)"))
            } else if item.hasMore {
                Button { model.detailID = item.id } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .frame(width: 16, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Details of \(item.title)"))
            }
        }
        .padding(.vertical, 5)
        .popover(isPresented: Binding { model.detailID == item.id } set: { if !$0 { model.detailID = nil } },
                 arrowEdge: .leading) { DetailView(model: model, item: item) }
    }

    /// A request can only be answered in the agent's own app, so it has no box, only the space for one.
    @ViewBuilder private var box: some View {
        if item.kind != .permission, item.state == .open {
            Button { isApproved ? model.undo(item) : model.approve(item) } label: {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(isApproved ? 1 : 0)
                    .frame(width: 15, height: 15).border(Style.faded).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .help(isApproved ? "Undo" : model.willContinue(item) ? "Approve, and tell \(item.agent.name) to go ahead" : "Approve")
            .accessibilityLabel(Text(verbatim: model.boxLabel(item)))
        } else {
            Color.clear.frame(width: 15, height: 15)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title).strikethrough(isApproved).lineLimit(model.willContinue(item) ? nil : 3)
            // Approving sends this to the agent, so it is shown word for word.
            if model.willContinue(item), let question = item.extraQuestion {
                Text(verbatim: question).font(Style.font(11))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(item.agent.name), \(item.status)")
                // The Claude app cannot be sent to an exact chat, so its name has to be readable here.
                if item.kind != .todo, let chatName = item.chatName {
                    Text(verbatim: chatName).lineLimit(1).truncationMode(.tail).help(Text(verbatim: chatName))
                }
            }
            .font(Style.font(11))
            .foregroundStyle(Style.faded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}

/// Moves the window, and rolls it up on a double-click.
private struct DragHandle: NSViewRepresentable {
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) { view.onDoubleClick = onDoubleClick }

    final class Handle: NSView {
        var onDoubleClick: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { onDoubleClick() } else { window?.performDrag(with: event) }
        }
    }
}
