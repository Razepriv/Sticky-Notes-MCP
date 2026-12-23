import Foundation
import TodoCore

extension Agent {
    var name: String { self == .claude ? "Claude" : "Codex" }
    /// The Codex app is part of ChatGPT, and keeps its own identifier.
    var appID: String { self == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex" }

    /// Where the agent's command is, or nil if it is not in `searchPath`.
    func executable(in searchPath: String) -> URL? {
        searchPath.split(separator: ":").lazy
            .map { URL(filePath: String($0)).appending(path: rawValue) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Tells the agent to go ahead with a question the user approved. The user's own permission settings apply.
    func continuing(_ item: Item, searchPath: String) throws -> Command {
        guard let chat = item.chat, let question = item.question else {
            throw Command.Failure(description: "nothing to continue")
        }
        guard let executable = executable(in: searchPath) else {
            throw Command.Failure(description: "\(name) is not in the search path")
        }
        let message = "Approved by the user. Go ahead with: \"\(question)\""
        let arguments = self == .claude
            ? ["-p", "--resume", chat.id, message]
            : ["exec", "resume", chat.id, message]
        return Command(executable: executable, arguments: arguments, folder: URL(filePath: chat.folder),
                       searchPath: searchPath)
    }
}

enum LoginShell {
    /// Apps opened from the Finder get a bare `PATH`, so the user's own shell is asked for the real one.
    static func searchPath() async throws -> String {
        let shell = getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
        let command = Command(executable: URL(filePath: shell), arguments: ["-lic", "printf '\\n@path=%s\\n' \"$PATH\""],
                              searchPath: "/usr/bin:/bin:/usr/sbin:/sbin")
        return try path(in: await command.run(limit: 10))
    }

    /// Startup files can print things too, so the answer has a mark.
    static func path(in output: String) throws -> String {
        guard let line = output.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("@path=") }) else {
            throw Command.Failure(description: "the login shell did not answer")
        }
        return String(line.dropFirst("@path=".count))
    }
}

/// `'` cannot appear inside single quotes, so it is closed, escaped, and opened again.
func shellQuoted(_ text: String) -> String {
    "'" + text.replacing("'", with: "'\\''") + "'"
}
