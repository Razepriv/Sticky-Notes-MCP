import AppKit
import Observation
import TodoCore

/// What the note shows, and what each click does.
@MainActor @Observable
final class NoteModel {
    static let undoTime: TimeInterval = 5
    static let runLimit: TimeInterval = 30 * 60
    static let shortList = 6

    struct Approval: Equatable {
        let date: Date
        /// The choice made when the user clicked, whatever the setting is by the time the undo has passed.
        let continuesAgent: Bool
    }

    private(set) var items: [Item] = []
    /// Crossed-off items that can still be undone. Nothing is saved until the time has passed.
    private(set) var approvals: [String: Approval] = [:]
    private(set) var notice: String?
    var isExpanded = false
    /// The item whose dialog is open.
    var detailID: String?

    let settings: Settings
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let desktop: any Desktop
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var store: Store?
    @ObservationIgnored private var runs: [String: Task<Void, Never>] = [:]

    init(folder: URL, settings: Settings, desktop: any Desktop = MacDesktop(), now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.settings = settings
        self.desktop = desktop
        self.now = now
    }

    var shownItems: ArraySlice<Item> { isExpanded ? items[...] : items.prefix(Self.shortList) }
    var hiddenCount: Int { items.count - shownItems.count }
    var waitingCount: Int { items.count { $0.state == .open && approvals[$0.id] == nil } }

    // MARK: Reading

    func start() {
        update { store in
            try store.failAllRuns(marker: "Couldn't confirm it finished")
            try store.deleteOldItems()
        }
        refresh()
    }

    /// Runs once a second. Reading a handful of rows costs less than working out whether they changed.
    func refresh() {
        for (id, approval) in approvals where now() >= approval.date + Self.undoTime { finish(id, approval) }
        update { store in
            let latest = try store.visibleItems()
            let open = Set(latest.filter { $0.state == .open }.map(\.id))
            // An item that was cleared or replaced in the meantime is no longer the one the user approved.
            if !approvals.keys.allSatisfy(open.contains) { approvals = approvals.filter { open.contains($0.key) } }
            if latest != items { items = latest }
            if let detailID, !latest.contains(where: { $0.id == detailID }) { self.detailID = nil }
        }
    }

    /// Every use of the database goes through here, so a damaged file is replaced wherever it is noticed.
    private func update(_ body: (Store) throws -> Void) {
        do {
            if store == nil {
                let opened = try Store.openReplacingDamaged(folder: folder, now: now)
                store = opened.store
                if opened.wasDamaged {
                    notice = "The note's file was damaged, so a new one was started. The old one is still in its folder."
                }
            }
            if let store { try body(store) }
            if notice == Self.unreadable { notice = nil }
        } catch {
            // Opened again next time. If the file is damaged, that replaces it.
            store = nil
            notice = notice ?? Self.unreadable
        }
    }

    private static let unreadable = "The note can't be read right now."

    func report(_ problem: String) { notice = problem }

    func dismissNotice() { notice = nil }

    // MARK: Approving

    func approve(_ item: Item) {
        guard item.kind != .permission, item.state == .open else { return }
        approvals[item.id] = Approval(date: now(), continuesAgent: willContinue(item))
        detailID = nil
    }

    func undo(_ item: Item) { approvals[item.id] = nil }

    func willContinue(_ item: Item) -> Bool {
        settings.continuesAfterApprove && item.kind == .question && item.question != nil && item.chat != nil
    }

    /// For a request whose chat is gone for good, so that nothing else would ever clear it.
    func dismiss(_ item: Item) {
        detailID = nil
        update { try $0.move(item.id, from: .open, to: .cleared) }
        refresh()
    }

    /// Tried again a second later if it doesn't work, for example because the chat is still busy with another
    /// question. If the user has answered in the chat since, `refresh` forgets the approval.
    private func finish(_ id: String, _ approval: Approval) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        update { store in
            guard try approval.continuesAgent ? store.startRun(id) : store.move(id, from: .open, to: .approved) else { return }
            approvals[id] = nil
            if approval.continuesAgent { runs[id] = Task { await continueAgent(item) } }
        }
    }

    private func continueAgent(_ item: Item) async {
        do {
            let command = try item.agent.continuing(item, searchPath: settings.searchPath)
            let reply = try await command.run(limit: Self.runLimit)
            update { try $0.finishRun(item.id, reply: reply) }
        } catch {
            let isQuitting = Task.isCancelled
            update {
                try $0.failRun(item.id, marker: isQuitting ? "Couldn't confirm it finished" : "Couldn't continue")
            }
            if !isQuitting { openChat(item) }
        }
        runs[item.id] = nil
    }

    /// Saves approvals that only close an item. Ones that would continue an agent stay open, and running agents stop.
    func quit() async {
        for (id, approval) in approvals where !approval.continuesAgent { finish(id, approval) }
        approvals = [:]
        let running = Array(runs.values)
        for run in running { run.cancel() }
        for run in running { await run.value }
    }

    // MARK: Opening

    func open(_ item: Item) {
        if item.kind == .todo { detailID = item.id } else { openChat(item) }
    }

    func openChat(_ item: Item) {
        guard desktop.isInstalled(item.agent.appID) else {
            notice = "\(item.agent.name) isn't installed."
            return
        }
        if let link = item.chatLink {
            desktop.open(link, with: item.agent.appID)
        } else {
            desktop.openApp(item.agent.appID)
        }
    }

    func openInTerminal(_ item: Item) {
        guard let claude = Agent.claude.executable(in: settings.searchPath),
              let script = item.terminalScript(claude: claude) else {
            notice = "The claude command wasn't found. Choose Connect agents… to look for it again."
            return
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "Claude \(UUID().uuidString.prefix(8)).command")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: 0o700]) else {
            notice = "Terminal couldn't be opened."
            return
        }
        desktop.open(file, with: nil)
    }

    func openLink(_ item: Item) {
        guard let link = item.link else { return }
        if !link.hasPrefix("/") {
            if let url = URL(string: link), url.scheme?.lowercased() == "https" { desktop.open(url, with: nil) }
        } else if FileManager.default.fileExists(atPath: link) {
            desktop.reveal(URL(filePath: link))
        } else {
            notice = "That file isn't there anymore."
        }
    }
}
