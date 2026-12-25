import AppKit
import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

/// Editing the agents' settings text.
struct AgentSettingsTests {
    private let helper = "/Applications/StickyNotesMCP.app/Contents/Helpers/sticky-notes"
    private let existing = """
        {
          "model": "opus",
          "zebra": 1.5,
          "hooks": {
            "Stop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "say done"
                  }
                ]
              }
            ]
          },
          "permissions": {
            "deny": [
              "Read(.env)"
            ],
            "allow": [
              "Bash(ls:*)"
            ]
          },
          "apple": null
        }

        """

    @Test(arguments: [Agent.claude, .codex])
    func disconnectingUndoesConnecting(agent: Agent) throws {
        let settings = AgentSettings(agent: agent)
        let connected = try settings.adding(helper: helper, to: existing)
        #expect(!settings.isPresent(in: existing))
        #expect(settings.isPresent(in: connected))
        #expect(connected.contains("say done"))
        #expect(try settings.removing(from: connected) == existing)
    }

    @Test func addsEveryEventOnceHoweverOftenItConnects() throws {
        let settings = AgentSettings(agent: .claude)
        let old = try settings.adding(helper: "/old/place/sticky-notes", to: existing)
        let text = try settings.adding(helper: helper, to: old)
        #expect(!text.contains("/old/place"))
        #expect(text.components(separatedBy: "'\(helper)' hook claude").count - 1 == 7)
        #expect(text.components(separatedBy: "mcp__sticky-notes__*").count - 1 == 1)
        for event in ["UserPromptSubmit", "PermissionRequest", "Notification", "PostToolUse", "PostToolUseFailure", "Stop", "Interrupt"] {
            #expect(text.contains("\"\(event)\": ["))
        }
    }

    @Test func givesCodexTimeForItsInterruptHook() throws {
        let text = try AgentSettings(agent: .codex).adding(helper: helper, to: "")
        let hooks = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [[String: Any]]]])["hooks"]
        let interrupt = try #require((hooks?["Interrupt"]?.first?["hooks"] as? [[String: Any]])?.first)
        #expect(interrupt["timeout"] as? Int == 3)
        #expect(interrupt["command"] as? String == "'\(helper)' hook codex")
        #expect(Set(hooks?.keys.map(\.self) ?? []) == ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt"])
        #expect(!text.contains("mcp__"))
    }

    @Test func keepsAnotherHookInTheSameGroup() throws {
        let text = """
            {
              "hooks": {
                "Stop": [
                  {
                    "hooks": [
                      {
                        "type": "command",
                        "command": "/x/sticky-notes hook claude"
                      },
                      {
                        "type": "command",
                        "command": "say sticky-notes"
                      }
                    ]
                  }
                ]
              }
            }
            """
        let result = try AgentSettings(agent: .claude).removing(from: text)
        #expect(result.contains("say sticky-notes"))
        #expect(!result.contains("/x/sticky-notes"))
    }

    @Test(arguments: ["{ not json", "[]", "null", #"{"hooks": []}"#, #"{"hooks": {"Stop": {}}}"#, #"{"permissions": {"allow": "x"}}"#])
    func refusesSettingsItDoesNotUnderstand(text: String) {
        #expect(throws: AgentSettings.Unreadable.self) { try AgentSettings(agent: .claude).adding(helper: helper, to: text) }
    }
    @Test func removesOnlyACommandThatIsNothingButOurHelper() throws {
        let text = #"""
            {
              "hooks": {
                "Stop": [
                  {
                    "hooks": [
                      {"type": "command", "command": "make && ~/bin/sticky-notes hook claude"},
                      {"type": "command", "command": "/x/sticky-notes hook claude"},
                      {"type": "command", "command": "'/a b/it'\\''s/sticky-notes' hook codex"}
                    ]
                  }
                ]
              }
            }
            """#
        let result = try AgentSettings(agent: .claude).removing(from: text)
        #expect(result.contains("make && ~/bin/sticky-notes hook claude"))
        #expect(!result.contains("/x/sticky-notes"))
        #expect(!result.contains("/a b/"))
    }

    @Test func aHelperPathWithSpacesAndQuotesIsOursToo() throws {
        let settings = AgentSettings(agent: .codex)
        let connected = try settings.adding(helper: #"/Users/me/Todo's "Notes"/sticky-notes"#, to: "")
        #expect(settings.isPresent(in: connected))
        #expect(!settings.isPresent(in: try settings.removing(from: connected)))
    }
}

/// The whole connection, in a temporary home folder. The agents' commands are stand-ins that act like the real ones:
/// `mcp add` refuses a name that exists in Claude and overwrites it in Codex, `mcp remove` of a missing server fails
/// in Claude and succeeds in Codex, and each keeps everything else in its file. A file named `fail-add` or
/// `fail-remove` in the folder makes that command fail.
@MainActor
struct ConnectorTests {
    private let claudeCommand = #"""
        FILE='.claude.json'
        echo "$*" >> "$ARGS"
        [ -e "${ARGS%/*}/fail-$2" ] && exit 1
        /usr/bin/python3 - "$HOME/$FILE" "$@" <<'PY'
        import json, os, sys
        path, args = sys.argv[1], sys.argv[2:]
        text = open(path).read() if os.path.exists(path) else ""
        data = json.loads(text) if text.strip() else {}
        servers = data.get("mcpServers", {})
        if args[1] == "add":
            if "sticky-notes" in servers: sys.exit(1)
            dash = args.index("--")
            servers["sticky-notes"] = {"type": "stdio", "command": args[dash + 1], "args": args[dash + 2:]}
        elif "sticky-notes" in servers:
            del servers["sticky-notes"]
        else:
            sys.exit(1)
        data["mcpServers"] = servers
        open(path, "w").write(json.dumps(data, indent=2) + "\n")
        PY
        """#

    private let codexCommand = #"""
        FILE='.codex/config.toml'
        echo "$*" >> "$ARGS"
        [ -e "${ARGS%/*}/fail-$2" ] && exit 1
        /usr/bin/python3 - "$HOME/$FILE" "$@" <<'PY'
        import os, sys
        path, args = sys.argv[1], sys.argv[2:]
        heading = "[mcp_servers.sticky-notes]"
        lines = open(path).read().splitlines(True) if os.path.exists(path) else []
        kept, skipping = [], False
        for line in lines:
            if line.strip().startswith("["):
                skipping = line.strip() == heading
            if not skipping:
                kept.append(line)
        text = "".join(kept)
        if args[1] == "add":
            dash = args.index("--")
            if text and not text.endswith("\n"): text += "\n"
            text += heading + '\ncommand = "' + args[dash + 1] + '"\n'
        open(path, "w").write(text)
        PY
        """#

    private func setUp(_ agent: Agent, helperFolder: String = "helpers") throws -> (app: App, connector: Connector) {
        let app = try App()
        try app.standIn(for: agent, agent == .claude ? claudeCommand : codexCommand)
        let helper = app.folder.appending(path: helperFolder).appending(path: "sticky-notes")
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: helper.path, contents: nil, attributes: [.posixPermissions: 0o755])
        let home = app.folder.appending(path: "home")
        for folder in [".claude", ".codex"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        return (app, Connector(agent: agent, helper: helper.path, searchPath: app.settings.searchPath, home: home,
                               now: { when }))
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func copies(in folder: URL) throws -> [String] {
        try names(in: folder).filter { $0.contains(".bak-") }
    }

    private func read(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }

    private func write(_ text: String, to file: URL) throws { try text.write(to: file, atomically: true, encoding: .utf8) }

    /// The message of what `work` throws, or nil if it finishes.
    private func problem(_ work: () async throws -> Void) async -> String? {
        do { try await work(); return nil } catch { return "\(error)" }
    }

    @Test func connectsClaudeAndDisconnectsIt() async throws {
        let (app, connector) = try setUp(.claude)
        try write(#"{"model": "opus"}"#, to: connector.hooksFile)
        #expect(connector.state == .notConnected)
        try await connector.connect()
        #expect(connector.state == .connected)
        let text = try read(connector.hooksFile)
        #expect(text.contains("\"model\": \"opus\""))
        #expect(text.contains("mcp__sticky-notes__*"))
        #expect(app.text("args") == "mcp add --scope user sticky-notes -- \(connector.helper) mcp claude\n")
        let copy = try #require(try copies(in: connector.home.appending(path: ".claude")).first)
        #expect(copy.hasPrefix("settings.json.bak-20270115"))
        #expect(try read(connector.home.appending(path: ".claude/\(copy)")) == #"{"model": "opus"}"#)

        try await connector.disconnect()
        #expect(connector.state == .notConnected)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
        #expect(try !read(connector.serverFile).contains("sticky-notes"))
        #expect(app.text("args") == """
            mcp add --scope user sticky-notes -- \(connector.helper) mcp claude
            mcp remove --scope user sticky-notes

            """)
    }

    @Test func theCommandsDoNotInheritTheirConfigVariables() throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        #expect(connector.environment.keys.contains("CLAUDE_CONFIG_DIR"))
        #expect(connector.environment["CLAUDE_CONFIG_DIR"]! == nil)
        #expect(connector.environment["CODEX_HOME"]! == nil)
        #expect(connector.environment["HOME"]! == connector.home.path)
    }

    @Test func disconnectWithoutAHooksFileCreatesNone() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try write("{}", to: connector.serverFile)
        try await connector.disconnect()
        #expect(!FileManager.default.fileExists(atPath: connector.hooksFile.path))
    }

    @Test func aCodexSectionWithoutTheApprovalIsOnlyPartlyConnected() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try write("[mcp_servers.sticky-notes]\ncommand = \"x\"\n", to: connector.serverFile)
        try write(try AgentSettings(agent: .codex).adding(helper: connector.helper, to: ""), to: connector.hooksFile)
        #expect(connector.state == .partly)
        try write("[mcp_servers.sticky-notes]\ndefault_tools_approval_mode = \"approve\"\ncommand = \"x\"\n", to: connector.serverFile)
        #expect(connector.state == .connected)
    }

    @Test func aHeadingWithACommentBehindItIsFound() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try write("[mcp_servers.sticky-notes] # mine\ndefault_tools_approval_mode = \"approve\"\ncommand = \"x\"\n", to: connector.serverFile)
        try write(try AgentSettings(agent: .codex).adding(helper: connector.helper, to: ""), to: connector.hooksFile)
        #expect(try connector.hasServer())
        #expect(connector.state == .connected)
        #expect(connector.disconnectingChanges.contains("Run: codex mcp remove sticky-notes"))
    }

    @Test func theCopyLineNamesOnlyTheFilesThatExist() throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        #expect(!connector.connectingChanges.contains { $0.hasPrefix("First, copy") })
        #expect(!connector.disconnectingChanges.contains { $0.hasPrefix("First, copy") })
        try write("{}", to: connector.hooksFile)
        let line = try #require(connector.disconnectingChanges.first)
        #expect(line.hasPrefix("First, copy ~/.codex/hooks.json"))
        #expect(!line.contains("config.toml"))
    }

    @Test func connectingCodexTwiceKeepsItsToolsAllowedOnce() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try write("kept = true\n", to: connector.serverFile)
        try await connector.connect()
        try await connector.connect()
        #expect(try read(connector.serverFile) == """
            kept = true
            [mcp_servers.sticky-notes]
            default_tools_approval_mode = "approve"
            command = "\(connector.helper)"

            """)
        #expect(connector.state == .connected)
    }

    @Test func theApprovalGoesUnderTheRealHeadingNotUnderAComment() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        let before = """
            [mcp_servers.other]
            command = "y"
            # Codex writes [mcp_servers.sticky-notes]
            """ + "\n"
        try write(before, to: connector.serverFile)
        try await connector.connect()
        #expect(try read(connector.serverFile) == before + """
            [mcp_servers.sticky-notes]
            default_tools_approval_mode = "approve"
            command = "\(connector.helper)"

            """)
    }

    @Test func changesNothingWhenTheSettingsCannotBeRead() async throws {
        let (app, connector) = try setUp(.claude)
        try write("{ broken", to: connector.hooksFile)
        #expect(await problem { try await connector.connect() } != nil)
        #expect(try read(connector.hooksFile) == "{ broken")
        #expect(app.text("args") == nil)
        #expect(try names(in: connector.home.appending(path: ".claude")) == ["settings.json"])
    }

    @Test func aServerFileThatCannotBeReadChangesNothing() async throws {
        let (app, connector) = try setUp(.claude)
        try write(#"{"model": "opus"}"#, to: connector.hooksFile)
        try write("{ broken", to: connector.serverFile)
        #expect(connector.state == .notConnected)
        #expect(await problem { try await connector.connect() } != nil)
        #expect(await problem { try await connector.disconnect() } != nil)
        #expect(try read(connector.hooksFile) == #"{"model": "opus"}"#)
        #expect(try read(connector.serverFile) == "{ broken")
        #expect(app.text("args") == nil)
        #expect(try copies(in: connector.home).isEmpty)
        #expect(try copies(in: connector.home.appending(path: ".claude")).isEmpty)
    }

    @Test func aLinkToAMissingFileIsRefusedBeforeAnyChange() async throws {
        let (app, connector) = try setUp(.claude)
        let target = connector.home.appending(path: "missing.json")
        try FileManager.default.createSymbolicLink(at: connector.hooksFile, withDestinationURL: target)
        let message = await problem { try await connector.connect() }
        #expect(message?.contains("does not exist") == true)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: connector.hooksFile.path) == target.path)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(app.text("args") == nil)
        #expect(try copies(in: connector.home.appending(path: ".claude")).isEmpty)
    }

    @Test func keepsALinkedSettingsFileAndItsPermissions() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        let real = connector.home.appending(path: "dotfiles.json")
        _ = FileManager.default.createFile(atPath: real.path, contents: Data("{}".utf8), attributes: [.posixPermissions: 0o640])
        try FileManager.default.createSymbolicLink(at: connector.hooksFile, withDestinationURL: real)
        try await connector.connect()
        #expect(try read(real).contains("hook claude"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: connector.hooksFile.path) == real.path)
        #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
    }

    @Test func theCopiesHoldWhatWasThereAndTwoChangesInOneSecondDoNotCollide() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try write(#"{"model": "opus"}"#, to: connector.hooksFile)
        try write(#"{"numStartups": 3}"#, to: connector.serverFile)
        try await connector.connect()
        try await connector.disconnect()
        let hookCopies = try copies(in: connector.home.appending(path: ".claude"))
        let serverCopies = try copies(in: connector.home)
        #expect(hookCopies.count == 2)
        #expect(serverCopies.count == 2)
        let first = try #require(hookCopies.first { !$0.hasSuffix("-2") })
        let second = try #require(hookCopies.first { $0.hasSuffix("-2") })
        #expect(try read(connector.home.appending(path: ".claude/\(first)")) == #"{"model": "opus"}"#)
        #expect(try read(connector.home.appending(path: ".claude/\(second)")).contains("mcp__sticky-notes__*"))
        let serverFirst = try #require(serverCopies.first { !$0.hasSuffix("-2") })
        #expect(try read(connector.home.appending(path: serverFirst)) == #"{"numStartups": 3}"#)
    }

    @Test func aHelperPathWithSpacesAndQuotesIsConnectedAndDisconnected() async throws {
        let (app, connector) = try setUp(.codex, helperFolder: #"Todo's "Notes" copy"#)
        try await connector.connect()
        #expect(connector.state == .connected)
        // The file is JSON, so the quotes in the path are escaped in its text: compare the decoded command.
        let file = try JSONSerialization.jsonObject(with: Data(read(connector.hooksFile).utf8)) as? [String: Any]
        let groups = (file?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        let commands = groups?.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.compactMap { $0["command"] as? String }
        #expect(commands?.contains(shellQuoted(connector.helper) + " hook codex") == true)
        #expect(app.text("args")?.contains(connector.helper) == true)
        try await connector.disconnect()
        #expect(connector.state == .notConnected)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
    }

    @Test func disconnectRunsRemoveOnlyWhenThereIsAServer() async throws {
        let (app, connector) = try setUp(.claude)
        try write(try AgentSettings(agent: .claude).adding(helper: connector.helper, to: "{}"), to: connector.hooksFile)
        #expect(connector.state == .partly)
        try await connector.disconnect()
        #expect(app.text("args") == nil)
        #expect(connector.state == .notConnected)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
    }

    @Test func disconnectWhoseRemoveFailsStillTakesTheHooksOutAndSaysWhy() async throws {
        let (app, connector) = try setUp(.claude)
        try await connector.connect()
        try Data().write(to: app.folder.appending(path: "fail-remove"))
        let message = await problem { try await connector.disconnect() }
        #expect(message?.contains(".claude.json") == true)
        #expect(message?.contains("exit code 1") == true)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
        #expect(connector.state == .partly)
    }

    @Test func disconnectWithoutTheCommandStillTakesTheHooksOut() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        try await connector.connect()
        let withoutCommand = Connector(agent: .claude, helper: connector.helper, searchPath: "/nowhere",
                                       home: connector.home, now: connector.now)
        let message = await problem { try await withoutCommand.disconnect() }
        #expect(message?.contains("wasn't found") == true)
        #expect(message?.contains(".claude.json") == true)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
        #expect(withoutCommand.state == .partly)
    }

    @Test func aSecondConnectThatFailsAtAddIsPartlyConnectedAndDisconnectCleansUp() async throws {
        let (app, connector) = try setUp(.claude)
        try await connector.connect()
        try Data().write(to: app.folder.appending(path: "fail-add"))
        let message = await problem { try await connector.connect() }
        #expect(connector.state == .partly)
        #expect(message?.contains("Connect") == true)
        #expect(message?.contains("Disconnect") == true)
        #expect(message?.contains(".bak-") == true)
        #expect(message?.contains("exit code 1") == true)

        try FileManager.default.removeItem(at: app.folder.appending(path: "fail-add"))
        try await connector.disconnect()
        #expect(connector.state == .notConnected)
        #expect(try !read(connector.hooksFile).contains("sticky-notes"))
        #expect(try !read(connector.serverFile).contains("sticky-notes"))
    }

    @Test func aCodexAddThatWritesNothingFailsAndLeavesTheFileAlone() async throws {
        let (app, connector) = try setUp(.codex)
        try app.standIn(for: .codex, #"echo "$*" >> "$ARGS""#)
        try write("kept = true\n", to: connector.serverFile)
        let message = await problem { try await connector.connect() }
        #expect(message?.contains("config.toml") == true)
        #expect(message?.contains("Disconnect") == true)
        #expect(connector.state == .notConnected)
        #expect(try read(connector.serverFile) == "kept = true\n")
        #expect(!FileManager.default.fileExists(atPath: connector.hooksFile.path))
    }

    @Test func theChangesListedAreTheChangesMade() throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder, with the helper and the homes, goes with it.
        let without = connector.connectingChanges.joined(separator: "\n")
        #expect(!without.contains("mcp remove"))
        #expect(without.contains("codex mcp add sticky-notes -- \(connector.helper) mcp codex"))
        #expect(without.contains("~/.codex/hooks.json"))
        #expect(without.contains("~/.codex/config.toml"))
        #expect(!connector.disconnectingChanges.contains("Run: codex mcp remove sticky-notes"))

        try write("[mcp_servers.sticky-notes]\ncommand = \"x\"\n", to: connector.serverFile)
        let changes = connector.connectingChanges
        let remove = try #require(changes.firstIndex(of: "Run: codex mcp remove sticky-notes"))
        let add = try #require(changes.firstIndex { $0.hasPrefix("Run: codex mcp add") })
        #expect(remove < add)
        #expect(connector.disconnectingChanges.contains("Run: codex mcp remove sticky-notes"))
    }

    // MARK: The offer on the first start

    /// Stand-ins for both agents that share one home folder, and the window that would offer to connect them.
    private func offerSetUp(_ agents: [Agent] = [.claude, .codex]) throws -> (app: App, home: URL, window: ConnectWindow, connections: [Connection]) {
        _ = NSApplication.shared
        let (app, connector) = try setUp(.claude)
        try FileManager.default.removeItem(at: app.folder.appending(path: "bin/claude"))
        for agent in agents { try app.standIn(for: agent, agent == .claude ? claudeCommand : codexCommand) }
        let connections = [Agent.claude, .codex].map { Connection(agent: $0, settings: app.settings, helper: connector.helper, home: connector.home) }
        return (app, connector.home, ConnectWindow(settings: app.settings, helper: connector.helper, home: connector.home), connections)
    }

    @Test func oneButtonConnectsBothAgents() async throws {
        let (app, home, _, connections) = try offerSetUp()
        let offer = Offer(connections)
        #expect(offer.buttonTitle == "Connect Claude and Codex")
        #expect(app.text("args") == nil)

        await offer.connect()
        #expect(offer.isDone && offer.waiting.isEmpty)
        #expect(connections.map(\.state) == [.connected, .connected])
        #expect(try read(home.appending(path: ".claude/settings.json")).contains("sticky-notes"))
        #expect(try read(home.appending(path: ".codex/hooks.json")).contains("sticky-notes"))
    }

    @Test func theOfferLeavesOutWhatTheUserUnticksAndWhatIsNotThere() async throws {
        let both = try offerSetUp()
        let offer = Offer(both.connections)
        offer.chosen.remove(.codex)
        #expect(offer.buttonTitle == "Connect Claude")
        await offer.connect()
        #expect(both.connections.map(\.state) == [.connected, .notConnected])
        #expect(!offer.isDone)

        let one = try offerSetUp([.codex])
        #expect(Offer(one.connections).buttonTitle == "Connect Codex")
    }

    @Test func anAgentThatFailsDoesNotStopTheOtherAndCanBeTriedAgain() async throws {
        let (app, home, _, connections) = try offerSetUp()
        defer { withExtendedLifetime(app) {} }
        let file = home.appending(path: ".claude.json")
        try write("not json", to: file)
        let offer = Offer(connections)
        await offer.connect()
        #expect(connections.map(\.state) == [.notConnected, .connected])
        #expect(try #require(connections[0].message).contains("nothing was changed"))
        #expect(try read(file) == "not json")
        #expect(offer.buttonTitle == "Connect Claude")

        try write("{}", to: file)
        await offer.connect()
        #expect(offer.isDone)
    }

    @Test func theOfferComesOnceAndOnlyWhenThereIsSomethingToConnect() async throws {
        let (app, _, window, connections) = try offerSetUp()
        let path = app.settings.searchPath
        await window.offer { throw Command.Failure(description: "no answer") }
        #expect(window.offerWindow == nil && !app.settings.hasOfferedConnect)

        await window.offer { path }
        #expect(window.offerWindow?.isVisible == true && app.settings.hasOfferedConnect)
        window.offerWindow?.close()
        // Opening the window changes nothing by itself.
        #expect(app.text("args") == nil && connections.map(\.state) == [.notConnected, .notConnected])

        await Offer(connections).connect()
        let later = ConnectWindow(settings: app.settings, helper: "/nowhere", home: app.folder.appending(path: "home"))
        await later.offer { path }
        #expect(later.offerWindow == nil)
    }
}
