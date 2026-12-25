import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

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
        // Checks that the program left behind is still there, not how long the run took: a busy machine is slow.
        let output = try await shell("sleep 30 & echo $!").run(limit: 60)
        let left = try #require(pid_t(output.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(left, 0) == 0)
        kill(left, SIGKILL)
    }

    @Test func findsTheLoginShellsPathAmongOtherOutput() throws {
        #expect(try LoginShell.path(in: "Welcome!\n@path=/a:/b c\nbye") == "/a:/b c")
        #expect(throws: Command.Failure.self) { try LoginShell.path(in: "Welcome!") }
    }

    /// A program that obeys SIGTERM and leaves a child that ignores it. The child writes its ID to `file`.
    private func leavesStubbornChild(_ file: URL) -> Command {
        shell("sh -c 'trap \"\" TERM; echo $$ > \(shellQuoted(file.path)); while :; do sleep 0.2; done' & wait")
    }

    private func childID(_ file: URL) -> pid_t? {
        (try? String(contentsOf: file, encoding: .utf8))
            .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    @Test func stopsChildrenThatIgnoreTheStopWhenTheTimeLimitPasses() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "child.pid")
        defer { if let id = childID(file) { kill(id, SIGKILL) } }

        await #expect(throws: Command.Failure.self) { try await leavesStubbornChild(file).run(limit: 0.5) }
        let id = try #require(childID(file))
        #expect(kill(id, 0) != 0)
    }

    @Test func stopsChildrenThatIgnoreTheStopWhenCancelled() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "child.pid")
        defer { if let id = childID(file) { kill(id, SIGKILL) } }

        let task = Task { try await leavesStubbornChild(file).run(limit: 30) }
        for _ in 0..<200 where childID(file) == nil { try await Task.sleep(for: .milliseconds(20)) }
        _ = try #require(childID(file))
        task.cancel()

        await #expect(throws: Command.Failure.self) { try await task.value }
        let id = try #require(childID(file))
        #expect(kill(id, 0) != 0)
    }

    @Test func aNilEnvironmentValueRemovesTheVariable() async throws {
        let command = Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", "echo ${HOME-gone}"],
                              searchPath: "/usr/bin:/bin", environment: ["HOME": nil])
        #expect(try await command.run(limit: 10) == "gone\n")
    }

    @Test func quotesTextForTheShell() async throws {
        let text = "it's $(whoami) `id` \"x\" \\ ; *"
        #expect(try await shell("printf %s \(shellQuoted(text))").run(limit: 10) == text)
    }
}
