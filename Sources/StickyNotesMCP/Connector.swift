import Foundation
import TodoCore

/// Connects one agent to the note, and disconnects it. Both files that change are copied first, and a step that
/// fails after that says how to get back.
struct Connector: Sendable {
    struct Problem: Error, CustomStringConvertible { let description: String }

    /// Connected means the hooks and the agent's entry are both there. Partly is what a stopped change leaves.
    enum State { case connected, partly, notConnected }

    let agent: Agent
    /// The full path of `sticky-notes` inside the app.
    let helper: String
    let searchPath: String
    var home = URL.homeDirectory
    var now: @Sendable () -> Date = { Date() }

    private var settings: AgentSettings { AgentSettings(agent: agent) }

    /// For the agents' own commands: their settings-folder variables are removed, so they write to the files shown.
    var environment: [String: String?] { ["HOME": home.path, "CLAUDE_CONFIG_DIR": nil, "CODEX_HOME": nil] }

    /// Where the hooks go. This app edits it.
    var hooksFile: URL { home.appending(path: agent == .claude ? ".claude/settings.json" : ".codex/hooks.json") }
    /// Where the agent's own command saves the MCP server.
    var serverFile: URL { home.appending(path: agent == .claude ? ".claude.json" : ".codex/config.toml") }

    /// The heading of the note's section in Codex's file, as Codex writes it or with quotes around the name.
    private static let codexHeadings = ["[mcp_servers.sticky-notes]", "[mcp_servers.\"sticky-notes\"]"]
    /// The line that lets Codex run the note's tools without asking, in the note's section.
    private static let codexApproval = "default_tools_approval_mode = \"approve\""

    /// The note's section in Codex's file: the index of its heading line, and the lines under it up to the next heading.
    /// A comment behind the heading does not count as part of its name.
    private static func codexSection(in text: String) -> (heading: Int, lines: ArraySlice<String>)? {
        let lines = text.components(separatedBy: "\n")
        guard let heading = lines.firstIndex(where: { codexHeadings.contains(headingName($0)) }) else { return nil }
        return (heading, lines[(heading + 1)...].prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") })
    }

    private static func headingName(_ line: String) -> String {
        String(line.prefix { $0 != "#" }).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func codexApproved(in text: String) -> Bool {
        codexSection(in: text)?.lines.contains { $0.trimmingCharacters(in: .whitespaces) == codexApproval } ?? false
    }

    /// Whether the agent's own entry for the note is in its file. Throws if that file is not readable.
    func hasServer() throws -> Bool {
        let text = try read(serverFile)
        if agent == .claude {
            guard text.trimmingCharacters(in: .whitespacesAndNewlines) != "" else { return false }
            guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                throw Problem(description: "\(shown(serverFile)) is not a JSON object.")
            }
            return (object["mcpServers"] as? [String: Any])?["sticky-notes"] != nil
        }
        return Self.codexSection(in: text) != nil
    }

    /// Connected when the hooks, the entry and, for Codex, the approval are all there. Anything in between is partly.
    /// If the agent's file cannot be read, the hooks decide alone.
    var state: State {
        let hooks = (try? read(hooksFile)).map(settings.isPresent) ?? false
        guard let entry = try? hasServer() else { return hooks ? .connected : .notConnected }
        if !hooks && !entry { return .notConnected }
        let approved = agent == .claude || Self.codexApproved(in: (try? read(serverFile)) ?? "")
        return hooks && entry && approved ? .connected : .partly
    }

    private var addArguments: [String] {
        (agent == .claude ? ["mcp", "add", "--scope", "user"] : ["mcp", "add"])
            + ["sticky-notes", "--", helper, "mcp", agent.rawValue]
    }
    private var removeArguments: [String] {
        (agent == .claude ? ["mcp", "remove", "--scope", "user"] : ["mcp", "remove"]) + ["sticky-notes"]
    }

    // MARK: What the user is asked to confirm

    /// The lines name every command and both files that are copied, in the order they run.
    var connectingChanges: [String] {
        var lines = copyLines
        if (try? hasServer()) == true { lines.append(commandLine(removeArguments)) }
        lines.append(commandLine(addArguments))
        lines.append(settings.rule.map { "In \(shown(hooksFile)), allow \($0) without asking." }
            ?? "In \(shown(serverFile)), let Sticky Notes MCP's own two tools run without asking.")
        lines.append("In \(shown(hooksFile)), run \(settings.command(helper)) on these events: \(settings.events.joined(separator: ", ")).")
        return lines
    }

    /// The lines name every command and both files that are copied, in the order they run.
    var disconnectingChanges: [String] {
        var lines = copyLines
        if (try? hasServer()) == true { lines.append(commandLine(removeArguments)) }
        lines.append("In \(shown(hooksFile)), take out Sticky Notes MCP's own entries. Everything else stays.")
        return lines
    }

    /// Names the files that exist, which are the ones copied. Nothing is named when neither exists.
    private var copyLines: [String] {
        let existing = [serverFile, hooksFile].filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return [] }
        let originals = existing.count == 1 ? "the original" : "the originals"
        return ["First, copy \(existing.map(shown).joined(separator: " and ")) next to \(originals), named with .bak and the time."]
    }

    private func commandLine(_ arguments: [String]) -> String {
        "Run: \(agent.rawValue) \(arguments.joined(separator: " "))"
    }

    private func shown(_ file: URL) -> String { file.path.replacing(home.path, with: "~", maxReplacements: 1) }

    // MARK: Making the changes

    /// Checks both files, then copies them, then runs the agent's commands and writes the hooks. A file that cannot be read
    /// stops everything before anything is copied.
    func connect() async throws {
        guard FileManager.default.isExecutableFile(atPath: helper) else {
            throw Problem(description: "Sticky Notes MCP's helper is missing. Build the app again.")
        }
        let server = try serverPresentBeforeChange()
        try readable(hooksFile) { try settings.adding(helper: helper, to: $0) }
        let copies = try backUp()
        do {
            // The agent refuses to add a name twice, and an older entry can point to another copy of the app.
            if server { try await run(removeArguments) }
            try await run(addArguments)
            if agent == .codex { try allowToolsInCodex() }
            // Read again: the agent may have saved its settings in the meantime.
            try write(settings.adding(helper: helper, to: read(hooksFile)), to: hooksFile)
        } catch {
            throw stopped(error, copies: copies)
        }
    }

    /// Copies both files, takes the note's entry out of the agent's file, and takes the hooks out. The hooks come out
    /// even if the agent's command cannot remove the entry; then the problem says where the entry still is.
    func disconnect() async throws {
        let server = try serverPresentBeforeChange()
        try readable(hooksFile) { try settings.removing(from: $0) }
        let copies = try backUp()
        var serverFailure: Error?
        if server {
            do { try await run(removeArguments) } catch { serverFailure = error }
        }
        do {
            // Written only if something changes: a file that was never there stays that way.
            let current = try read(hooksFile)
            let text = try settings.removing(from: current)
            if text != current { try write(text, to: hooksFile) }
        } catch {
            throw stopped(error, copies: copies)
        }
        if let serverFailure {
            throw Problem(description: "Sticky Notes MCP is still in \(shown(serverFile)). Reason: \(detail(serverFailure)) "
                + "Its hooks are taken out. \(copiesText(copies))")
        }
    }

    private func serverPresentBeforeChange() throws -> Bool {
        do { return try hasServer() } catch {
            throw Problem(description: "\(shown(serverFile)) can't be read, so nothing was changed. (\(error))")
        }
    }

    /// Throws, saying nothing was changed, if `edit` cannot make sense of the file.
    private func readable(_ file: URL, _ edit: (String) throws -> String) throws {
        do { _ = try edit(try read(file)) } catch {
            throw Problem(description: "\(shown(file)) can't be read, so nothing was changed. (\(error))")
        }
    }

    /// Copies both files that exist, so that a copy is there before anything changes.
    private func backUp() throws -> [URL] {
        try [serverFile, hooksFile].compactMap(copy)
    }

    /// Copies a file next to itself, named with .bak and the time. A name already taken gets -2, -3 and so on.
    private func copy(_ file: URL) throws -> URL? {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return nil }
        let stamp = now().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                              timeZone: .current, calendar: .init(identifier: .gregorian)))
        var copy = URL(filePath: "\(file.path).bak-\(stamp)")
        var number = 1
        while files.fileExists(atPath: copy.path) {
            number += 1
            copy = URL(filePath: "\(file.path).bak-\(stamp)-\(number)")
        }
        do {
            try files.copyItem(at: file.resolvingSymlinksInPath(), to: copy)
        } catch {
            throw Problem(description: "Couldn't copy \(shown(file)) (\(error.localizedDescription)), so nothing was changed.")
        }
        return copy
    }

    /// Codex has no command for this, so the approval goes under the note's heading. The heading must be a line of its
    /// own, and nothing is added if the note's section already has the approval.
    private func allowToolsInCodex() throws {
        let text = try read(serverFile)
        guard let section = Self.codexSection(in: text) else {
            throw Problem(description: "Sticky Notes MCP is missing from \(shown(serverFile)).")
        }
        guard !Self.codexApproved(in: text) else { return }
        var lines = text.components(separatedBy: "\n")
        lines.insert(Self.codexApproval, at: section.heading + 1)
        try write(lines.joined(separator: "\n"), to: serverFile)
    }

    /// Runs the agent's own command. Its own settings directory variables are removed, so it writes to the files shown.
    private func run(_ arguments: [String]) async throws {
        let name = "\(agent.rawValue) \(arguments.joined(separator: " "))"
        guard let executable = agent.executable(in: searchPath) else {
            throw Problem(description: "The \(agent.rawValue) command wasn't found.")
        }
        do {
            _ = try await Command(executable: executable, arguments: arguments, folder: home, searchPath: searchPath,
                                  environment: environment).run(limit: 30)
        } catch {
            throw Problem(description: "\(name) failed: \(error).")
        }
    }

    /// What a change that stopped after its copies were made leaves, and how to finish or undo it.
    private func stopped(_ error: Error, copies: [URL]) -> Problem {
        Problem(description: "\(detail(error)) Some changes may already have been made. Connect tries again, and Disconnect "
            + "takes everything out. \(copiesText(copies))")
    }

    private func detail(_ error: Error) -> String {
        (error as? Problem)?.description ?? error.localizedDescription
    }

    private func copiesText(_ copies: [URL]) -> String {
        copies.isEmpty
            ? "No file existed before, so there are no copies."
            : "The copies from before are \(copies.map(shown).joined(separator: " and "))."
    }

    // MARK: Files

    /// A missing file counts as empty. A link to a missing file is refused, because writing would replace the link.
    private func read(_ file: URL) throws -> String {
        let files = FileManager.default
        if (try? files.destinationOfSymbolicLink(atPath: file.path)) != nil, !files.fileExists(atPath: file.path) {
            throw Problem(description: "\(shown(file)) is a link to a file that does not exist.")
        }
        guard files.fileExists(atPath: file.path) else { return "" }
        do {
            return try String(contentsOf: file, encoding: .utf8)
        } catch {
            throw Problem(description: "\(shown(file)) can't be read (\(error.localizedDescription)).")
        }
    }

    /// Follows a link instead of replacing it with a file, and keeps the file's permissions.
    private func write(_ text: String, to file: URL) throws {
        let files = FileManager.default
        let target = file.resolvingSymlinksInPath()
        do {
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let permissions = try? files.attributesOfItem(atPath: target.path)[.posixPermissions]
            try Data(text.utf8).write(to: target, options: .atomic)
            try files.setAttributes([.posixPermissions: permissions ?? 0o600], ofItemAtPath: target.path)
        } catch {
            throw Problem(description: "Saving \(shown(file)) failed (\(error.localizedDescription)).")
        }
    }
}
