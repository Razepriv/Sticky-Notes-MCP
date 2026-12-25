import AppKit
import Observation
import TodoCore

/// What the note shows, and what each click does.
@MainActor @Observable
final class NoteModel {
    static let undoTime: TimeInterval = 5
    static let runLimit: TimeInterval = 30 * 60
    static let shortList = 6
    static let longestLeaving: TimeInterval = 10
    static let interrupted = "Couldn't confirm it finished"
    static let failed = "Couldn't continue"

    struct Approval: Equatable {
        let date: Date
        /// The choice made when the user clicked. The setting may change before the undo time has passed.
        let continuesAgent: Bool
    }

    /// An approved item that is already saved, but whose row stays until the creature has thrown it away.
    private struct Leaving {
        let item: Item
        let index: Int
        let since: Date
        var isTorn = false
    }

    enum Page { case list, stars }

    /// How a run ended. It is kept until the database has taken it.
    private enum Outcome {
        case reply(String)
        case failure(String)
    }

    private(set) var items: [Item] = [] {
        didSet {
            let kept = Set(items.map(\.id))
            isGrowing = items.count > oldValue.count
            if oldValue.contains(where: { !kept.contains($0.id) }) { onDeparture() }
        }
    }
    /// Whether the last change made room for something, or closed a gap.
    @ObservationIgnored private(set) var isGrowing = false
    /// Crossed-off items that can still be undone. Nothing is saved until the time has passed.
    private(set) var approvals: [String: Approval] = [:]
    private var leaving: [String: Leaving] = [:]
    /// How far the creature has crossed out each title it is working on or has done.
    var ink: [String: Double] = [:]
    private(set) var notice: String?
    var isExpanded = false
    /// The item whose dialog is open.
    var detailID: String?
    /// The page on top.
    var page = Page.list
    /// Called when a box is ticked. True if someone will cross out the title, and `ink` says how far that is.
    @ObservationIgnored var onTicked: (Item) -> Bool = { _ in false }
    @ObservationIgnored var onUndone: (Item) -> Void = { _ in }
    /// Called when an approved item leaves the note, while its row is still there. True if someone will take the row
    /// away, with `tear` and then `release`.
    @ObservationIgnored var onApproved: (Item) -> Bool = { _ in false }
    /// Called when something new is waiting, but not for what was there when the app started.
    @ObservationIgnored var onArrival: () -> Void = {}
    /// Called when an item has left the note, for whatever reason.
    @ObservationIgnored var onDeparture: () -> Void = {}
    @ObservationIgnored var onStar: () -> Void = {}
    /// Every item that has been on the note since the app started. Nil before the note has been read.
    @ObservationIgnored private var seen: Set<String>?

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
    var waitingCount: Int { items.count { $0.state == .open && !isCrossedOut($0) } }
    /// Ticked, whether or not that can still be undone.
    func isCrossedOut(_ item: Item) -> Bool { approvals[item.id] != nil || leaving[item.id] != nil }
    /// Its line has been torn off, and only the space for it is left.
    func isTorn(_ item: Item) -> Bool { leaving[item.id]?.isTorn == true }

    var date: Date { now() }

    // MARK: Stars

    var hasStarToday: Bool { settings.starDays.contains(StarMonth.key(now())) }

    /// One star a day, for clearing the note. How it was cleared does not matter: answering in a chat counts too.
    private func earnStar() {
        guard !hasStarToday else { return }
        settings.starDays = (settings.starDays + [StarMonth.key(now())]).suffix(366)
        onStar()
    }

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
        if latest.isEmpty, !items.isEmpty { earnStar() }
        if let seen, latest.contains(where: { !seen.contains($0.id) }) { onArrival() }
        seen = (seen ?? []).union(shown)
        // Whatever becomes of the show, a row does not stay for longer than this.
        for (id, row) in leaving where now().timeIntervalSince(row.since) >= Self.longestLeaving { leaving[id] = nil }
        var rows = latest
        for row in leaving.values.sorted(by: { $0.index < $1.index }) where !shown.contains(row.item.id) {
            rows.insert(row.item, at: min(row.index, rows.count))
        }
        if rows != items { items = rows }
        for id in Array(ink.keys) where !rows.contains(where: { $0.id == id }) { ink[id] = nil }
        if let detailID, !latest.contains(where: { $0.id == detailID }) { self.detailID = nil }
    }

    /// Every use of the database goes through here, so a damaged file is replaced wherever it is noticed.
    private func update(_ body: (Store) throws -> Void) {
        do {
            if store == nil {
                let opened = try Store.openReplacingDamaged(folder: folder, now: now)
                store = opened.store
                if opened.wasDamaged {
                    // The items were lost, not dealt with, so there is no star for it.
                    items = []
                    leaving = [:]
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
        guard !isQuitting, item.kind != .permission, item.state == .open, !isCrossedOut(item) else { return }
        approvals[item.id] = Approval(date: now(), continuesAgent: willContinue(item))
        detailID = nil
        if onTicked(item) { ink[item.id] = 0 }
    }

    func undo(_ item: Item) {
        guard approvals[item.id] != nil else { return }
        approvals[item.id] = nil
        ink[item.id] = nil
        onUndone(item)
    }

    // MARK: Leaving

    func tear(_ id: String) { leaving[id]?.isTorn = true }

    func release(_ id: String) {
        guard leaving.removeValue(forKey: id) != nil else { return }
        items.removeAll { $0.id == id }
        ink[id] = nil
    }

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
            let isMoved = try store.move(id, from: .open, to: .approved)
            if isMoved, let index = items.firstIndex(where: { $0.id == id }), onApproved(items[index]) {
                ink[id] = ink[id] ?? 1
                leaving[id] = Leaving(item: items[index], index: index, since: now())
            }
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
            if try store.visibleItems().isEmpty, !items.isEmpty { earnStar() }
        }
        approvals = [:]
        let running = Array(runs.values)
        for run in running { run.cancel() }
        for run in running { await run.value }
        update { try saveOutcomes($0) }
    }

    // MARK: Opening

    func open(_ item: Item) {
        guard leaving[item.id] == nil else { return }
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
