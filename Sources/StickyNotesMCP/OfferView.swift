import SwiftUI
import TodoCore

/// What the app offers the first time it opens: one button that connects every agent on this Mac.
@MainActor @Observable
final class Offer {
    /// The agents that could be connected when the window opened. They stay listed afterwards, with the result.
    let connections: [Connection]
    var chosen: Set<Agent>
    private(set) var isWorking = false

    init(_ all: [Connection]) {
        connections = all.filter { $0.isInstalled && $0.state != .connected }
        chosen = Set(connections.map(\.agent))
    }

    /// What the button would connect. An agent that failed stays, so the button tries it again.
    var waiting: [Connection] { connections.filter { chosen.contains($0.agent) && $0.state != .connected } }
    var isDone: Bool { connections.allSatisfy { $0.state == .connected } }

    var buttonTitle: String {
        if isWorking { return "Connecting…" }
        return waiting.isEmpty ? "Connect" : "Connect \(waiting.map(\.agent.name).joined(separator: " and "))"
    }

    /// One after the other. An agent that fails says why in its own row, and does not stop the next one.
    func connect() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        for connection in waiting { await connection.connect() }
    }
}

struct OfferView: View {
    @Bindable var offer: Offer
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect your agents").font(.title2.bold())
            if offer.connections.isEmpty {
                paragraph("Sticky Notes MCP shows what Claude Code and Codex need from you, but neither was found on this Mac. Once you have one, choose “Connect agents…” in the note’s right-click menu.")
            } else {
                paragraph("Then your note shows when they finish, ask you something or need permission.")
                ForEach(offer.connections) { row($0) }
                paragraph("To disconnect them later, choose “Connect agents…” in the note’s right-click menu.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                if offer.isWorking { ProgressView().controlSize(.small) }
                if offer.connections.isEmpty || offer.isDone {
                    Button("Done", action: close).buttonStyle(.borderedProminent)
                } else {
                    Button("Not now", action: close).disabled(offer.isWorking)
                    // Not the default button: the window opens by itself, and a Return typed elsewhere must not press it.
                    Button { Task { await offer.connect() } } label: { Text(verbatim: offer.buttonTitle) }
                        .buttonStyle(.borderedProminent)
                        .disabled(offer.isWorking || offer.waiting.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 480, alignment: .leading)
        .fixedSize()
    }

    private func paragraph(_ text: LocalizedStringKey) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func row(_ connection: Connection) -> some View {
        let agent = connection.agent
        VStack(alignment: .leading, spacing: 8) {
            if connection.state == .connected {
                Label { Text(verbatim: agent.name) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    .font(.headline)
            } else {
                Toggle(isOn: Binding { offer.chosen.contains(agent) } set: { isOn in
                    if isOn { offer.chosen.insert(agent) } else { offer.chosen.remove(agent) }
                }) { Text(verbatim: agent.name).font(.headline) }
                    .disabled(offer.isWorking)
            }
            if let message = connection.message {
                Text(verbatim: message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } else if offer.chosen.contains(agent) {
                ChangeList(changes: connection.connectingChanges) { EmptyView() }
            }
        }
    }
}
