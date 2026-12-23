import Foundation
import Testing
import TodoCore
@testable import TodoNote

/// Editing the agents' settings text.
struct AgentSettingsTests {
    private let helper = "/Applications/TodoNote.app/Contents/Helpers/todo-note"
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
        let old = try settings.adding(helper: "/old/place/todo-note", to: existing)
        let text = try settings.adding(helper: helper, to: old)
        #expect(!text.contains("/old/place"))
        #expect(text.components(separatedBy: "'\(helper)' hook claude").count - 1 == 7)
        #expect(text.components(separatedBy: "mcp__todo-note__*").count - 1 == 1)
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
                        "command": "/x/todo-note hook claude"
                      },
                      {
                        "type": "command",
                        "command": "say todo-note"
                      }
                    ]
                  }
                ]
              }
            }
            """
        let result = try AgentSettings(agent: .claude).removing(from: text)
        #expect(result.contains("say todo-note"))
        #expect(!result.contains("/x/todo-note"))
    }

    @Test(arguments: ["{ not json", "[]", "null", #"{"hooks": []}"#, #"{"hooks": {"Stop": {}}}"#, #"{"permissions": {"allow": "x"}}"#])
    func refusesSettingsItDoesNotUnderstand(text: String) {
        #expect(throws: AgentSettings.Unreadable.self) { try AgentSettings(agent: .claude).adding(helper: helper, to: text) }
    }
}

/// The whole connection, in a temporary home folder with a stand-in for the agent's command.
@MainActor
struct ConnectorTests {
    /// Like the real one: `mcp add` writes the server, and refuses to do it twice.
    private let standIn = #"""
        echo "$*" >> "$ARGS"
        case "$1 $2" in
          "mcp add") grep -q todo-note "$HOME/$FILE" 2>/dev/null && exit 1
            printf '[mcp_servers.todo-note]\ncommand = "x"\n' >> "$HOME/$FILE" ;;
          "mcp remove") grep -q todo-note "$HOME/$FILE" 2>/dev/null || exit 1
            printf 'kept = true\n' > "$HOME/$FILE" ;;
        esac
        """#

    private func setUp(_ agent: Agent) throws -> (app: App, connector: Connector) {
        let app = try App()
        let file = agent == .claude ? ".claude.json" : ".codex/config.toml"
        try app.standIn(for: agent, "FILE='\(file)'\n" + standIn)
        let helper = app.folder.appending(path: "todo-note")
        _ = FileManager.default.createFile(atPath: helper.path, contents: nil, attributes: [.posixPermissions: 0o755])
        let home = app.folder.appending(path: "home")
        for folder in [".claude", ".codex"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        return (app, Connector(agent: agent, helper: helper.path, searchPath: app.settings.searchPath, home: home,
                               now: { Date(timeIntervalSince1970: 1_800_000_000) }))
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func connectsClaudeAndDisconnectsIt() async throws {
        let (app, connector) = try setUp(.claude)
        try #"{"model": "opus"}"#.write(to: connector.hooksFile, atomically: true, encoding: .utf8)
        #expect(!connector.isConnected)
        try await connector.connect()
        #expect(connector.isConnected)
        let text = try String(contentsOf: connector.hooksFile, encoding: .utf8)
        #expect(text.contains("\"model\": \"opus\""))
        #expect(text.contains("mcp__todo-note__*"))
        let helper = connector.helper
        #expect(app.text("args") == """
            mcp remove --scope user todo-note
            mcp add --scope user todo-note -- \(helper) mcp claude

            """)
        let copies = try names(in: connector.home.appending(path: ".claude")).filter { $0.contains(".bak-") }
        #expect(copies.count == 1)
        #expect(copies.first?.hasPrefix("settings.json.bak-2027011") == true)

        try FileManager.default.removeItem(at: connector.home.appending(path: ".claude/\(copies[0])"))
        try await connector.disconnect()
        #expect(!connector.isConnected)
        #expect(try String(contentsOf: connector.hooksFile, encoding: .utf8).contains("todo-note") == false)
    }

    @Test func connectingCodexTwiceKeepsItsToolsAllowed() async throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }  // Its folder is deleted with it.
        try "kept = true\n".write(to: connector.serverFile, atomically: true, encoding: .utf8)
        try await connector.connect()
        for file in try names(in: connector.home.appending(path: ".codex")) where file.contains(".bak-") {
            try FileManager.default.removeItem(at: connector.home.appending(path: ".codex/\(file)"))
        }
        try await connector.connect()
        #expect(try String(contentsOf: connector.serverFile, encoding: .utf8) == """
            kept = true
            [mcp_servers.todo-note]
            default_tools_approval_mode = "approve"
            command = "x"

            """)
        #expect(connector.isConnected)
    }

    @Test func changesNothingWhenTheSettingsCannotBeRead() async throws {
        let (app, connector) = try setUp(.claude)
        try "{ broken".write(to: connector.hooksFile, atomically: true, encoding: .utf8)
        await #expect(throws: Connector.Problem.self) { try await connector.connect() }
        #expect(try String(contentsOf: connector.hooksFile, encoding: .utf8) == "{ broken")
        #expect(app.text("args") == nil)
        #expect(try names(in: connector.home.appending(path: ".claude")) == ["settings.json"])
    }

    @Test func addsNoHooksWhenTheAgentsCommandFails() async throws {
        let (app, connector) = try setUp(.claude)
        try app.standIn(for: .claude, "exit 1")
        await #expect(throws: Connector.Problem.self) { try await connector.connect() }
        #expect(!connector.isConnected)
    }

    @Test func keepsALinkedSettingsFileAndItsPermissions() async throws {
        let (app, connector) = try setUp(.claude)
        defer { withExtendedLifetime(app) {} }
        let real = connector.home.appending(path: "dotfiles.json")
        _ = FileManager.default.createFile(atPath: real.path, contents: Data("{}".utf8), attributes: [.posixPermissions: 0o640])
        try FileManager.default.createSymbolicLink(at: connector.hooksFile, withDestinationURL: real)
        try await connector.connect()
        #expect(try String(contentsOf: real, encoding: .utf8).contains("hook claude"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: connector.hooksFile.path) == real.path)
        #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
    }

    @Test func saysExactlyWhatItWillChange() throws {
        let (app, connector) = try setUp(.codex)
        defer { withExtendedLifetime(app) {} }
        let text = connector.connectingChanges.joined(separator: "\n")
        #expect(text.contains("codex mcp add todo-note -- \(connector.helper) mcp codex"))
        #expect(text.contains("~/.codex/hooks.json"))
        #expect(text.contains("~/.codex/config.toml"))
    }
}
