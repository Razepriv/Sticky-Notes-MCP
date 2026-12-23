import AppKit
import SwiftUI
import TodoCore

/// What the Connect agents window shows for one agent.
@MainActor @Observable
final class Connection: Identifiable {
    enum Step { case connect, disconnect }

    let agent: Agent
    private let settings: Settings
    private(set) var state: Connector.State = .notConnected
    private(set) var isWorking = false
    private(set) var message: String?
    /// The change waiting for the user's yes.
    var step: Step?

    init(agent: Agent, settings: Settings) {
        self.agent = agent
        self.settings = settings
        refresh()
    }

    private var connector: Connector {
        Connector(agent: agent, helper: Bundle.main.bundleURL.appending(path: "Contents/Helpers/todo-note").path,
                  searchPath: settings.searchPath)
    }

    var isInstalled: Bool { agent.executable(in: settings.searchPath) != nil }

    var stateText: String {
        switch state {
        case .connected: "Connected"
        case .partly: "Partly connected"
        case .notConnected: "Not connected"
        }
    }

    var changes: [String] {
        switch step {
        case .connect: connector.connectingChanges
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
                    : "Connected. Codex runs new hooks only after you allow them: type /hooks in Codex and trust Todo Note's."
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
                GroupBox("This will change") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(connection.changes, id: \.self) { change in
                            Text(verbatim: change).font(.callout).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            Spacer()
                            Button("Cancel") { connection.step = nil }
                            Button("Make these changes") { Task { await connection.confirm() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(6)
                }
            } else if let message = connection.message {
                Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
final class ConnectWindow {
    private let settings: Settings
    /// Made once, so a change that is running keeps its place when the window is opened again.
    private let connections: [Connection]
    private var window: NSWindow?

    init(settings: Settings) {
        self.settings = settings
        connections = [Agent.claude, .codex].map { Connection(agent: $0, settings: settings) }
    }

    func show() async {
        // Looked up each time, so a command that has moved is found again.
        if let path = try? await LoginShell.searchPath() { settings.searchPath = path }
        connections.forEach { $0.reopen() }
        if window == nil {
            let host = NSHostingController(rootView: ConnectView(connections: connections))
            host.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: host)
            window.title = "Connect agents"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
