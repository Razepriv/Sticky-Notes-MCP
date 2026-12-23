import AppKit
import Observation
import TodoCore

/// What the note shows, and what each click does.
@MainActor @Observable
final class NoteModel {
    static let undoTime: TimeInterval = 5
    static let runLimit: TimeInterval = 30 * 60
    static let shortList = 6
    static let interrupted = "Couldn't confirm it finished"
    static let failed = "Couldn't continue"

    struct Approval: Equatable {
        let date: Date
        /// The choice made when the user clicked. The setting may change before the undo time has passed.
        let continuesAgent: Bool
    }

    /// How a run ended. It is kept until the database has taken it.
    private enum Outcome {
        case reply(String)
        case failure(String)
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
    /// Run results by item ID, until the database has taken them.
    @ObservationIgnored private var outcomes: [String: Outcome] = [:]
    /// Set once the runs a crash left behind are cleaned up. No approval is finished before that.
    @ObservationIgnored private var isCleanedUp = false
    /// Set by `quit`. Nothing new starts after it.
    @ObservationIgnored private var isQuitting = false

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

    /// Reads the note. The cleanup of runs left by a crash, and any saving that failed, is tried again by `refresh`.
    func start() {
        refresh()
    }

    /// Runs once a second. Reading a handful of rows costs less than working out whether they changed.
    func refresh() {
        guard !isQuitting else { return }
        update { store in
            if !isCleanedUp {
                try store.failAllRuns(marker: Self.interrupted)
                try store.deleteOldItems()
                isCleanedUp = true
            }
            try saveOutcomes(store)
            try readNote(store)
            let due = approvals.filter { now() >= $0.value.date + Self.undoTime }
            guard !due.isEmpty else { return }
            for (id, approval) in due { try finish(id, approval, store) }
            try readNote(store)
        }
    }

    /// Reads what the note shows. An approval is forgotten only when its item is no longer open. A covered
    /// item is still open, so its approval stays.
    private func readNote(_ store: Store) throws {
        let latest = try store.visibleItems()
        let shown = Set(latest.map(\.id))
        for id in Array(approvals.keys) where !shown.contains(id) {
            if try store.state(of: id) != .open { approvals[id] = nil }
        }
        if latest != items { items = latest }
        if let detailID, !latest.contains(where: { $0.id == detailID }) { self.detailID = nil }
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
        // A second click changes nothing: it must not restart the time or change the choice.
        guard !isQuitting, item.kind != .permission, item.state == .open, approvals[item.id] == nil else { return }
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

    /// Finishes an approval whose time has passed. One that continues the agent is sent only if the setting is
    /// still on, and only while its item is visible: a covered question waits until the request is answered.
    /// Otherwise the item is closed at once. If the chat is busy with another question, the approval waits
    /// and is tried again a second later. If the user has answered in the chat since, `readNote` forgets it.
    private func finish(_ id: String, _ approval: Approval, _ store: Store) throws {
        if approval.continuesAgent && settings.continuesAfterApprove {
            guard let item = items.first(where: { $0.id == id }), try store.startRun(id) else { return }
            approvals[id] = nil
            runs[id] = Task { await continueAgent(item) }
        } else {
            try store.move(id, from: .open, to: .approved)
            approvals[id] = nil
        }
    }

    private func continueAgent(_ item: Item) async {
        let outcome: Outcome
        do {
            let command = try item.agent.continuing(item, searchPath: settings.searchPath)
            outcome = .reply(try await command.run(limit: Self.runLimit))
        } catch {
            let wasStopped = Task.isCancelled
            outcome = .failure(wasStopped ? Self.interrupted : Self.failed)
            if !wasStopped { openChat(item) }
        }
        runs[item.id] = nil
        outcomes[item.id] = outcome
        update { try saveOutcomes($0) }
    }

    /// Saves run results. A result leaves the list only once the database has taken it, so a busy database
    /// delays it instead of losing it.
    private func saveOutcomes(_ store: Store) throws {
        for (id, outcome) in outcomes {
            switch outcome {
            case .reply(let reply): try store.finishRun(id, reply: reply)
            case .failure(let marker): try store.failRun(id, marker: marker)
            }
            outcomes[id] = nil
        }
    }

    /// Stops the runs and saves what they produce. Approvals that only close their item are saved now. Ones that
    /// would continue an agent are dropped, so nothing is sent, and their items stay open.
    func quit() async {
        isQuitting = true
        update { store in
            for (id, approval) in approvals where !approval.continuesAgent {
                try store.move(id, from: .open, to: .approved)
                approvals[id] = nil
            }
        }
        approvals = [:]
        let running = Array(runs.values)
        for run in running { run.cancel() }
        for run in running { await run.value }
        update { try saveOutcomes($0) }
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
