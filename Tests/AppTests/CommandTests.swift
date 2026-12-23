import Foundation
import Testing
import TodoCore
@testable import TodoNote

struct CommandTests {
    private func shell(_ script: String) -> Command {
        Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", script], folder: URL(filePath: "/private/tmp"),
                searchPath: "/usr/bin:/bin", environment: ["EXTRA": "yes"])
    }

    @Test func returnsWhatTheProgramPrinted() async throws {
        #expect(try await shell("pwd; echo $PATH $EXTRA; echo hidden >&2").run(limit: 10) == "/private/tmp\n/usr/bin:/bin yes\n")
    }

    @Test func throwsWhenTheProgramFailsOrIsMissing() async {
        await #expect(throws: Command.Failure.self) { try await shell("echo half; exit 3").run(limit: 10) }
        let missing = Command(executable: URL(filePath: "/nowhere/claude"), arguments: [], searchPath: "")
        await #expect(throws: (any Error).self) { try await missing.run(limit: 10) }
    }

    @Test func stopsAtTheLimitEvenIfTheProgramRefuses() async {
        let start = Date()
        await #expect(throws: Command.Failure.self) { try await shell("trap '' TERM; sleep 60").run(limit: 0.2) }
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func doesNotWaitForWhatTheProgramLeavesRunning() async throws {
        let start = Date()
        #expect(try await shell("sleep 5 & echo done").run(limit: 30) == "done\n")
        #expect(Date().timeIntervalSince(start) < 4)
    }

    @Test func findsTheLoginShellsPathAmongOtherOutput() throws {
        #expect(try LoginShell.path(in: "Welcome!\n@path=/a:/b c\nbye") == "/a:/b c")
        #expect(throws: Command.Failure.self) { try LoginShell.path(in: "Welcome!") }
    }

    @Test func quotesTextForTheShell() async throws {
        let text = "it's $(whoami) `id` \"x\" \\ ; *"
        #expect(try await shell("printf %s \(shellQuoted(text))").run(limit: 10) == text)
    }
}
