import Foundation
import TodoCore

/// Connects one agent to the note, and disconnects it.
struct Connector: Sendable {
    struct Problem: Error, CustomStringConvertible { let description: String }

    let agent: Agent
    /// The full path of `todo-note` inside the app.
    let helper: String
    let searchPath: String
    var home = URL.homeDirectory
    var now: @Sendable () -> Date = { Date() }

    private var settings: AgentSettings { AgentSettings(agent: agent) }

    /// Where the hooks go. This app edits it.
    var hooksFile: URL { home.appending(path: agent == .claude ? ".claude/settings.json" : ".codex/hooks.json") }
    /// Where the agent's own command saves the MCP server.
    var serverFile: URL { home.appending(path: agent == .claude ? ".claude.json" : ".codex/config.toml") }

    var isConnected: Bool { (try? read(hooksFile)).map(settings.isPresent) ?? false }

    private var addArguments: [String] {
        (agent == .claude ? ["mcp", "add", "--scope", "user"] : ["mcp", "add"])
            + ["todo-note", "--", helper, "mcp", agent.rawValue]
    }
    private var removeArguments: [String] {
        (agent == .claude ? ["mcp", "remove", "--scope", "user"] : ["mcp", "remove"]) + ["todo-note"]
    }

    // MARK: What the user is asked to confirm

    var connectingChanges: [String] {
        let events = settings.events.joined(separator: ", ")
        let allowing = settings.rule.map { "In \(shown(hooksFile)), allow \($0) without asking." }
            ?? "In \(shown(serverFile)), let Todo Note's own two tools run without asking."
        return [
            "Run: \(agent.rawValue) \(addArguments.joined(separator: " "))",
            "In \(shown(hooksFile)), run \(settings.command(helper)) on these events: \(events).",
            allowing,
            "Before that, save a copy of each file next to it, ending in .bak and the time.",
        ]
    }

    var disconnectingChanges: [String] {
        [
            "Run: \(agent.rawValue) \(removeArguments.joined(separator: " "))",
            "In \(shown(hooksFile)), take out Todo Note's own entries. Everything else stays.",
            "Before that, save a copy of each file next to it, ending in .bak and the time.",
        ]
    }

    private func shown(_ file: URL) -> String { file.path.replacing(home.path, with: "~", maxReplacements: 1) }

    // MARK: Making the changes

    func connect() async throws {
        guard FileManager.default.isExecutableFile(atPath: helper) else {
            throw Problem(description: "Todo Note's helper is missing. Build the app again.")
        }
        try await change({ try settings.adding(helper: helper, to: $0) }) {
            // The agent refuses to add a name twice, and an earlier one can point to another copy of the app.
            _ = try? await run(removeArguments)
            try await run(addArguments)
            if agent == .codex { try allowToolsInCodex() }
        }
    }

    func disconnect() async throws {
        try await change(settings.removing) { _ = try? await run(removeArguments) }
    }

    /// Nothing is changed unless the settings can be read, and there are copies of both files.
    private func change(_ edit: (String) throws -> String, server: () async throws -> Void) async throws {
        do {
            _ = try edit(read(hooksFile))
        } catch {
            throw Problem(description: "\(shown(hooksFile)) can't be read, so nothing was changed. (\(error))")
        }
        for file in [serverFile, hooksFile] { try backUp(file) }
        try await server()
        // Read again: the agent may have saved its settings in the meantime.
        try write(edit(read(hooksFile)), to: hooksFile)
    }

    private func run(_ arguments: [String]) async throws {
        guard let executable = agent.executable(in: searchPath) else {
            throw Problem(description: "The \(agent.rawValue) command wasn't found.")
        }
        do {
            _ = try await Command(executable: executable, arguments: arguments, folder: home, searchPath: searchPath,
                                  environment: ["HOME": home.path]).run(limit: 30)
        } catch {
            throw Problem(description: "\(agent.rawValue) \(arguments.prefix(2).joined(separator: " ")) failed: \(error)")
        }
    }

    /// Codex has no command for this, so the line goes under the heading Codex has just written.
    private func allowToolsInCodex() throws {
        let heading = "[mcp_servers.todo-note]\n"
        let text = try read(serverFile)
        guard text.contains(heading) else {
            throw Problem(description: "Todo Note is missing from \(shown(serverFile)).")
        }
        try write(text.replacing(heading, with: heading + "default_tools_approval_mode = \"approve\"\n", maxReplacements: 1),
                  to: serverFile)
    }

    // MARK: Files

    /// A missing file counts as empty.
    private func read(_ file: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8)
    }

    private func backUp(_ file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let stamp = now().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                              timeZone: .current, calendar: .init(identifier: .gregorian)))
        let source = file.resolvingSymlinksInPath()
        try FileManager.default.copyItem(at: source, to: URL(filePath: file.path + ".bak-\(stamp)"))
    }

    private func write(_ text: String, to file: URL) throws {
        let files = FileManager.default
        // Follows a link instead of replacing it with a file.
        let target = file.resolvingSymlinksInPath()
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let permissions = try? files.attributesOfItem(atPath: target.path)[.posixPermissions]
        try Data(text.utf8).write(to: target, options: .atomic)
        try files.setAttributes([.posixPermissions: permissions ?? 0o600], ofItemAtPath: target.path)
    }
}
