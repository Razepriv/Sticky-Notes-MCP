import AppKit
import SwiftUI
import TodoCore

/// What the Connect agents window shows for one agent.
@MainActor @Observable
final class Connection: Identifiable {
    enum Step { case connect, disconnect }

    let agent: Agent
    private let settings: Settings
    private let helper: String
    private let home: URL
    private(set) var state: Connector.State = .notConnected
    private(set) var isWorking = false
    private(set) var message: String?
    /// The change waiting for the user's yes.
    var step: Step?

    init(agent: Agent, settings: Settings, helper: String, home: URL) {
        self.agent = agent
        self.settings = settings
        self.helper = helper
        self.home = home
        refresh()
    }

    private var connector: Connector {
        Connector(agent: agent, helper: helper, searchPath: settings.searchPath, home: home)
    }

    var isInstalled: Bool { agent.executable(in: settings.searchPath) != nil }

    var stateText: String {
        switch state {
        case .connected: "Connected"
        case .partly: "Partly connected"
        case .notConnected: "Not connected"
        }
    }

    var connectingChanges: [String] { connector.connectingChanges }

    var changes: [String] {
        switch step {
        case .connect: connectingChanges
        case .disconnect: connector.disconnectingChanges
        case nil: []
        }
    }

    func refresh() { state = connector.state }

    /// Called when the window is opened again. An old message or an unconfirmed step goes, unless a change is running.
    func reopen() {
        guard !isWorking else { return }
        step = nil
        message = nil
        refresh()
    }

    /// For a button that already shows what will change, so there is no second question.
    func connect() async {
        guard !isWorking else { return }
        step = .connect
        await confirm()
    }

    func confirm() async {
        guard let step, !isWorking else { return }
        self.step = nil
        isWorking = true
        defer { isWorking = false; refresh() }
        do {
            switch step {
            case .connect:
                try await connector.connect()
                message = agent == .claude
                    ? "Connected. New chats will use the note."
                    : "Connected. Codex runs new hooks only after you allow them: type /hooks in Codex and trust Sticky Notes MCP's."
            case .disconnect:
                try await connector.disconnect()
                message = "Disconnected."
            }
        } catch {
            message = "\(error)"
        }
    }
}

struct ConnectView: View {
    let connections: [Connection]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(connections) { AgentSection(connection: $0) }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        .fixedSize()
    }
}

private struct AgentSection: View {
    @Bindable var connection: Connection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: connection.agent.name).font(.headline)
                Text(verbatim: connection.stateText).foregroundStyle(.secondary)
                Spacer()
                if connection.isWorking { ProgressView().controlSize(.small) }
                // Available unless there is nothing to take out, even when the agent's command is gone.
                Button("Disconnect") { connection.step = .disconnect }.disabled(connection.state == .notConnected)
                Button("Connect") { connection.step = .connect }.disabled(!connection.isInstalled)
            }
            .disabled(connection.isWorking)
            if !connection.isInstalled {
                Text("The \(connection.agent.rawValue) command wasn't found.").foregroundStyle(.secondary)
            }
            if connection.step != nil {
                ChangeList(changes: connection.changes) {
                    HStack {
                        Spacer()
                        Button("Cancel") { connection.step = nil }
                        Button("Make these changes") { Task { await connection.confirm() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else if let message = connection.message {
                Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Every change that connecting or disconnecting makes, before it is made.
struct ChangeList<Buttons: View>: View {
    let changes: [String]
    @ViewBuilder let buttons: Buttons

    var body: some View {
        GroupBox("This will change") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(changes, id: \.self) { change in
                    Text(verbatim: change).font(.callout).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                buttons
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }
}

/// The two windows that connect agents: the one from the menu, and the offer the first time the app opens.
@MainActor
final class ConnectWindow {
    private let settings: Settings
    /// Made once, so a change that is running keeps its place when the window is opened again.
    private let connections: [Connection]
    private var window: NSWindow?
    private(set) var offerWindow: NSWindow?

    init(settings: Settings, helper: String = Bundle.main.bundleURL.appending(path: "Contents/Helpers/sticky-notes").path,
         home: URL = .homeDirectory) {
        self.settings = settings
        connections = [Agent.claude, .codex].map { Connection(agent: $0, settings: settings, helper: helper, home: home) }
    }

    func show() async {
        // Looked up each time, so a command that has moved is found again.
        if let path = try? await LoginShell.searchPath() { settings.searchPath = path }
        connections.forEach { $0.reopen() }
        let window = window ?? makeWindow("Connect agents", ConnectView(connections: connections))
        self.window = window
        bringUp(window)
    }

    /// Offers to connect the agents, once. If the shell does not say where they are, the next start tries again.
    func offer(searchPath: () async throws -> String = LoginShell.searchPath) async {
        guard let path = try? await searchPath() else { return }
        settings.searchPath = path
        settings.hasOfferedConnect = true
        connections.forEach { $0.reopen() }
        let offer = Offer(connections)
        // Nothing to say if every agent on this Mac is already connected.
        if offer.connections.isEmpty, connections.contains(where: \.isInstalled) { return }
        let window = makeWindow("Sticky Notes MCP", OfferView(offer: offer) { [weak self] in self?.offerWindow?.close() })
        offerWindow = window
        bringUp(window)
    }

    private func makeWindow(_ title: String, _ view: some View) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        // The view's own size, which the window would otherwise take only after it is centered.
        window.setContentSize(host.view.fittingSize)
        window.center()
        return window
    }

    private func bringUp(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
