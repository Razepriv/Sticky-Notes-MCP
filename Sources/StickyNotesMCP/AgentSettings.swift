import Foundation
import JavaScriptCore
import TodoCore

/// Adds Sticky Notes MCP's own entries to an agent's JSON settings, and takes them out again.
/// JavaScript does the editing because, unlike Foundation, it keeps everything else in its order.
struct AgentSettings {
    struct Unreadable: Error, CustomStringConvertible { let description: String }

    let agent: Agent

    /// Every event the helper handles. See "Hooks" in the design.
    var events: [String] {
        let both = ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt"]
        return agent == .claude ? both + ["Notification", "PostToolUseFailure"] : both
    }

    /// Lets Claude use the note's two tools without asking. Codex keeps this setting elsewhere.
    var rule: String? { agent == .claude ? "mcp__sticky-notes__*" : nil }

    func adding(helper: String, to text: String) throws -> String { try edit(text, command: command(helper)) }

    func removing(from text: String) throws -> String { try edit(text, command: nil) }

    func isPresent(in text: String) -> Bool { (try? removing(from: text)).map { $0 != text } ?? false }

    func command(_ helper: String) -> String { "\(shellQuoted(helper)) hook \(agent.rawValue)" }

    private func edit(_ text: String, command: String?) throws -> String {
        guard let context = JSContext() else { throw Unreadable(description: "JavaScript is not available") }
        // Codex stops an Interrupt hook after 1 second unless it is given more.
        let timeouts = agent == .codex ? ["Interrupt": 3] : [:]
        let result = context.evaluateScript(Self.script)?
            .call(withArguments: [text, command ?? NSNull(), events, timeouts, rule ?? NSNull()])
        if let problem = context.exception { throw Unreadable(description: problem.toString()) }
        guard let result, result.isString else { throw Unreadable(description: "no result") }
        return result.toString()
    }

    private static let script = #"""
        (function (text, command, events, timeouts, rule) {
          const isObject = value => value !== null && typeof value === "object" && !Array.isArray(value);
          // Only a command that is nothing but our helper: its path as shellQuoted writes it, or a plain absolute path.
          const isOurs = hook => isObject(hook) && typeof hook.command === "string" &&
            /^(?:'(?:[^']|'\\'')*\/sticky-notes'|\/[^\s'"]*\/sticky-notes) hook (?:claude|codex)$/.test(hook.command);
          const expect = (isFine, name) => { if (!isFine) throw new Error(name + " is not in the expected form"); };

          const settings = text.trim() === "" ? {} : JSON.parse(text);
          expect(isObject(settings), "The file");
          expect(settings.hooks === undefined || isObject(settings.hooks), "hooks");
          expect(settings.permissions === undefined || isObject(settings.permissions), "permissions");
          let changed = false;

          const hooks = settings.hooks ?? {};
          for (const [event, groups] of Object.entries(hooks)) {
            if (!Array.isArray(groups)) { expect(!events.includes(event), "hooks." + event); continue; }
            const kept = groups.flatMap(group => {
              if (!isObject(group) || !Array.isArray(group.hooks) || !group.hooks.some(isOurs)) return [group];
              changed = true;
              const others = group.hooks.filter(hook => !isOurs(hook));
              return others.length ? [{ ...group, hooks: others }] : [];
            });
            if (kept.length || !groups.length) hooks[event] = kept; else delete hooks[event];
          }
          const permissions = settings.permissions ?? {};
          expect(permissions.allow === undefined || Array.isArray(permissions.allow), "permissions.allow");
          if (rule !== null && permissions.allow?.includes(rule)) {
            changed = true;
            permissions.allow = permissions.allow.filter(other => other !== rule);
            if (!permissions.allow.length) delete permissions.allow;
          }

          if (command !== null) {
            changed = true;
            for (const event of events) {
              const hook = { type: "command", command };
              if (timeouts[event]) hook.timeout = timeouts[event];
              hooks[event] = [...(hooks[event] ?? []), { hooks: [hook] }];
            }
            if (rule !== null) permissions.allow = [...(permissions.allow ?? []), rule];
          }
          if (!changed) return text;

          for (const [name, value] of Object.entries({ hooks, permissions })) {
            if (Object.keys(value).length) settings[name] = value; else delete settings[name];
          }
          return JSON.stringify(settings, null, 2) + (text === "" || text.endsWith("\n") ? "\n" : "");
        })
        """#
}
