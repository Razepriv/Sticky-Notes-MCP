import SwiftUI
import TodoCore

/// What the window does for the note.
@MainActor
struct NoteActions {
    enum Corner {
        case hover(Bool)
        /// How far the pointer has moved since it took hold of the corner.
        case pull(CGSize)
        case letGo(CGSize, velocity: CGSize)
        /// Without a pointer, for VoiceOver.
        case turn
    }

    var pin: () -> Void = {}
    var corner: (Corner) -> Void = { _ in }
    /// Where a row is in the window. Nil once it is gone.
    var place: (String, CGRect?) -> Void = { _, _ in }
    /// Where the lines of a row's title are in the window.
    var lines: (String, [CGRect]) -> Void = { _, _ in }
    var settings: () -> Void = {}
}

/// The words on the paper. The paper itself is drawn below them, by `PaperStage`.
struct NoteView: View {
    let model: NoteModel
    var actions = NoteActions()
    var onResize: (CGSize) -> Void = { _ in }

    var body: some View {
        NotePage(model: model, page: model.page, actions: actions)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
            .padding(Style.margins)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct NotePage: View {
    let model: NoteModel
    let page: NoteModel.Page
    var actions = NoteActions()
    /// For the picture on a sheet that is being peeled off. A picture cannot scroll.
    var isPicture = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Pinning, rolling up, and moving make no sense for a note that hangs from the menu bar.
    private var isAttached: Bool { model.settings.place == .menuBar }
    private var look: Look { model.settings.look }
    private var isRolledUp: Bool { !isAttached && model.settings.isRolledUp }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isRolledUp {
                // Room for the tube that the rest of the paper is wound into.
                Color.clear.frame(height: 18)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // A page that is turned goes at once: what is seen leaving is the sheet above it.
                    switch page {
                    case .list: content.transition(.identity)
                    case .stars: StarPage(model: model).transition(.identity)
                    }
                }
                // Stays until the paper has rolled up over it.
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.linear(duration: 0.01).delay(0.4))))
            }
        }
        .frame(width: Style.width)
        .overlay(alignment: .bottomTrailing) { if !isRolledUp, !isPicture { corner } }
        .font(look.hand(17))
        .foregroundStyle(look.ink)
        .environment(\.colorScheme, .light)
        .environment(\.look, look)
        .fixedSize()
    }

    private var header: some View {
        HStack {
            Text(verbatim: "\(model.waitingCount) waiting")
                .font(look.hand(15))
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy, value: model.waitingCount)
            Spacer()
        }
        .padding(.leading, 14)
        .frame(height: 40, alignment: .bottom)
        .overlay { if !isAttached, !isPicture { DragHandle { model.settings.isRolledUp.toggle() } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sticky Notes MCP, \(model.waitingCount) waiting")
        .accessibilityActions {
            if !isAttached {
                Button(model.settings.isRolledUp ? "Unroll" : "Roll up") { model.settings.isRolledUp.toggle() }
            }
        }
        .overlay(alignment: .top) { if !isAttached, !isPicture { pin } }
        .overlay(alignment: .bottomTrailing) { gear }
    }

    private var gear: some View {
        Button(action: actions.settings) {
            Image(systemName: "gearshape").font(.system(size: 12, weight: .medium)).foregroundStyle(look.faded)
                .frame(width: 30, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 6)
        .help("Change the paper, the creature, the sounds and more")
        .accessibilityLabel("Settings")
    }

    /// The pin is drawn with the paper. This is only the place to click it.
    private var pin: some View {
        let isPinned = model.settings.place == .onDesktop
        return Button(action: actions.pin) { Color.clear.frame(width: 30, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help(isPinned ? "Pull out the pin, and the note stays in front of everything" : "Push in the pin, and the note stays on the desktop")
            .accessibilityLabel(isPinned ? "Keep in front" : "Keep on the desktop")
    }

    private var corner: some View {
        Color.clear.frame(width: 46, height: 40).contentShape(Rectangle())
            .onHover { actions.corner(.hover($0)) }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { actions.corner(.pull($0.translation)) }
                .onEnded { actions.corner(.letGo($0.translation, velocity: $0.velocity)) })
            .help(page == .list ? "Peel the page off to see your stars" : "Peel the page off to see the list")
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(page == .list ? "Show the star chart" : "Show the list")
            .accessibilityAction { actions.corner(.turn) }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.items.isEmpty {
                AllClear(hasStar: model.hasStarToday, isPicture: isPicture)
            } else if isPicture {
                rows.frame(maxHeight: Style.listHeight, alignment: .top)
                    .padding(.trailing, Style.flagReach).clipped().padding(.trailing, -Style.flagReach)
            } else {
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows.padding(.trailing, Style.flagReach) }.scrollIndicatorsFlash(onAppear: true)
                        .padding(.trailing, -Style.flagReach)
                }
                .frame(maxHeight: Style.listHeight)
                .fixedSize(horizontal: false, vertical: true)
            }
            if model.items.count > NoteModel.shortList {
                Button(model.isExpanded ? "Show less" : "+\(model.hiddenCount) more") { model.isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .font(look.hand(14))
                    .foregroundStyle(look.faded)
                    .padding(.top, 5)
            }
            if let notice = model.notice {
                Button { model.dismissNotice() } label: {
                    Text(verbatim: notice).font(look.small(11.5)).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(7)
                        .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 2))
                        .shadow(color: .black.opacity(0.16), radius: 1.5, y: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Dismisses this message")
                .padding(.top, 8)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 14, bottom: 34, trailing: 14))
        .animation(reduceMotion || isPicture ? nil : .spring(response: 0.4, dampingFraction: 1), value: model.shownItems.map(\.id))
    }

    private var rows: some View {
        let ids = model.shownItems.map(\.id)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(model.shownItems, id: \.id) { item in
                ItemRow(model: model, item: item, isPicture: isPicture) { actions.lines(item.id, $0) }
                    .opacity(model.isTorn(item) ? 0 : 1)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { actions.place(item.id, $0) }
                    .onDisappear { actions.place(item.id, nil) }
                    // Gone at once: what is seen leaving is the torn strip above it.
                    .transition(.asymmetric(insertion: .landing(isStill: reduceMotion), removal: .opacity.animation(.easeOut(duration: 0.07))))
                    .animation(reduceMotion || isPicture ? nil : motion(of: ids.firstIndex(of: item.id) ?? 0, in: ids.count), value: ids)
            }
        }
    }

    /// Each row has its own weight, so they move one after the other and never into each other: the last row goes first
    /// when they make room, and the first row when they close a gap.
    private func motion(of index: Int, in count: Int) -> Animation {
        let turn = model.isGrowing ? count - 1 - index : index
        // What leaves is out of the way before the others move.
        return .spring(response: 0.4, dampingFraction: 0.74).delay((model.isGrowing ? 0 : 0.07) + Double(min(turn, 6)) * 0.028)
    }
}

/// An item comes down onto the paper. It gets bigger as it nears the eye, not lower, so it is never over another row.
private struct Landing: ViewModifier {
    let isAbove: Bool

    func body(content: Content) -> some View {
        content.scaleEffect(isAbove ? 1.14 : 1).rotationEffect(.degrees(isAbove ? -2.5 : 0)).opacity(isAbove ? 0 : 1)
    }
}

private extension AnyTransition {
    static func landing(isStill: Bool) -> AnyTransition {
        guard !isStill else { return .opacity }
        // The rows below make room first.
        return .modifier(active: Landing(isAbove: true), identity: Landing(isAbove: false))
            .animation(.spring(response: 0.26, dampingFraction: 0.66).delay(0.22))
    }
}

/// An empty note, with today's star slapped on it if there is one.
private struct AllClear: View {
    let hasStar: Bool
    let isPicture: Bool
    @State private var isStuck = false
    @Environment(\.look) private var look
    @State private var light = CGPoint(x: -0.5, y: -0.7)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            if hasStar {
                FoilStar(light: light).frame(width: 78, height: 78)
                    .rotationEffect(.degrees(isStuck || isPicture ? -9 : 50))
                    .scaleEffect(isStuck || isPicture ? 1 : 2.4)
                    .opacity(isStuck || isPicture ? 1 : 0)
                Text(verbatim: "All clear!").font(look.hand(22))
                Text(verbatim: "You got today's star.").font(look.hand(14)).foregroundStyle(look.faded)
            } else {
                VStack(spacing: 2) {
                    Text(verbatim: "Nothing waiting.")
                    if look.creature != .none, !look.name.isEmpty {
                        Text(verbatim: "\(look.name) is having a nap.").font(look.hand(14))
                    }
                }
                .foregroundStyle(look.faded).padding(.vertical, 30)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard case .active(let point) = phase else { return }
            light = CGPoint(x: point.x / 112 - 1, y: point.y / 60 - 1)
        }
        .onAppear {
            guard !isPicture else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.62).delay(0.35)) { isStuck = true }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ItemRow: View {
    /// How long a new row is in the air, in seconds.
    static let landing = 0.36

    let model: NoteModel
    let item: Item
    var isPicture = false
    /// Tells where the lines of the title are in the window.
    var onLines: ([CGRect]) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.look) private var look

    private var isApproved: Bool { model.isCrossedOut(item) }
    private var canUndo: Bool { model.approvals[item.id] != nil && !isPicture }
    /// The creature's pen sets this moment by moment. Without a creature the line draws itself.
    private var ink: Double { isApproved ? model.ink[item.id] ?? 1 : 0 }

    var body: some View {
        OnLines(height: look.lineHeight) { row }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 9) {
            box
            Button { model.open(item) } label: { text }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: model.rowLabel(item)))
                .accessibilityHint(item.kind == .todo ? "Shows details" : "Opens the chat")
            if item.hasMore {
                Button { model.detailID = item.id } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(look.faded)
                        .frame(width: 16, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(isApproved || isPicture ? 0 : 1)
                .disabled(isApproved)
                .padding(.trailing, item.kind == .todo ? 0 : 4)
                .accessibilityLabel(Text(verbatim: "Details of \(item.title)"))
            }
        }
        // Beside the last line, which makes room for it, so the title does not move when the box is ticked.
        .overlay(alignment: .bottomTrailing) { if canUndo { undoButton.padding(.trailing, 2).transition(.opacity) } }
        .padding(.top, 6)
        .padding(.bottom, look.lineHeight == nil ? 6 : 2)
        .overlay(alignment: .topTrailing) {
            PageFlag(kind: item.kind).offset(x: Style.flagReach, y: 10)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: isApproved)
        .popover(isPresented: Binding { !isPicture && model.detailID == item.id } set: { if !$0 { model.detailID = nil } },
                 arrowEdge: .leading) { DetailView(model: model, item: item) }
    }

    private var undoButton: some View {
        Button { model.undo(item) } label: {
            HStack(spacing: 5) {
                if let approval = model.approvals[item.id] { TimeLeft(since: approval.date, now: model.date) }
                Text("Undo")
            }
        }
        .buttonStyle(PaperButton())
        .accessibilityLabel(Text(verbatim: "Undo approving \(item.title)"))
    }

    /// A request can only be answered in the agent's own app, so it has no box, only the space for one.
    @ViewBuilder private var box: some View {
        if item.kind != .permission, item.state == .open {
            Button { isApproved ? model.undo(item) : model.approve(item) } label: {
                outline.stroke(look.stroke, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 14, height: 14)
                    .overlay {
                        InkTick().trim(from: 0, to: isApproved ? 1 : 0)
                            .stroke(look.stroke, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                            .opacity(isApproved ? 1 : 0)
                    }
                    .frame(width: 20, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressedInk())
            .help(isApproved ? "Undo" : model.willContinue(item) ? "Approve, and tell \(item.agent.name) to go ahead" : "Approve")
            .accessibilityLabel(Text(verbatim: model.boxLabel(item)))
        } else {
            Color.clear.frame(width: 20, height: 22)
        }
    }

    /// Typed words go with a neat box.
    private var outline: AnyShape {
        look.lettering == .clean ? AnyShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous)) : AnyShape(InkBox(seed: item.id))
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title).lineLimit(model.willContinue(item) ? nil : 3)
                .textRenderer(InkStrike(progress: ink, seed: item.id, pen: look.stroke))
                .lineSpacing(look.titleSpacing)
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in if !isPicture { lineFinder(layouts) } }
                .padding(.top, look.titleDrop)
            // Approving sends this to the agent, so it is shown word for word.
            if model.willContinue(item), let question = item.extraQuestion {
                Text(verbatim: question).font(look.small(12))
            }
            VStack(alignment: .leading, spacing: 0) {
                if let whom = item.whom {
                    Text(verbatim: "For \(whom)").font(look.hand(13)).foregroundStyle(look.stroke)
                        .lineLimit(1).truncationMode(.tail).help(Text(verbatim: whom))
                }
                // The Claude app cannot be sent to an exact chat, so its name has to be readable here.
                if let place = item.place {
                    Text(verbatim: place).lineLimit(1).truncationMode(.tail).help(Text(verbatim: place))
                }
                Text(verbatim: "\(item.agent.name), \(isApproved ? "approved" : item.status)")
                    .lineLimit(1)
                    .padding(.trailing, canUndo ? 74 : 0)
            }
            .font(look.small(11))
            .foregroundStyle(look.faded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}

extension ItemRow {
    private func lineFinder(_ layouts: Text.LayoutKey.Value) -> some View {
        GeometryReader { space in
            let corner = space.frame(in: .global).origin
            let start = layouts.first.map { space[$0.origin] } ?? .zero
            let lines: [CGRect] = layouts.first?.layout.map { line in
                line.typographicBounds.rect.offsetBy(dx: corner.x + start.x, dy: corner.y + start.y)
            } ?? []
            Color.clear.onChange(of: lines, initial: true) { onLines(lines) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A ring that empties while an approval can still be taken back.
private struct TimeLeft: View {
    let since: Date
    let now: Date
    @State private var part = 1.0
    @Environment(\.look) private var look

    var body: some View {
        Circle().trim(from: 0, to: part)
            .stroke(look.stroke, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: 9, height: 9)
            .onAppear {
                let left = max(0, NoteModel.undoTime - now.timeIntervalSince(since))
                part = left / NoteModel.undoTime
                withAnimation(.linear(duration: left)) { part = 0 }
            }
            .accessibilityHidden(true)
    }
}

/// Reacts the moment it is pressed.
private struct PressedInk: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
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
