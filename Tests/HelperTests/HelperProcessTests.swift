import Foundation
import SQLite3
import Testing
import TodoCore

private final class BundleMarker {}

/// Runs the built helper as an agent would.
final class HelperProcessTests {
    let home = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString)")

    /// Every test has ended its helpers by now, so the folder can go.
    deinit { try? FileManager.default.removeItem(at: home) }

    /// SwiftPM builds the helper next to the test bundle.
    static let helper = Bundle(for: BundleMarker.self).bundleURL
        .deletingLastPathComponent().appending(path: "sticky-notes")

    func start(_ arguments: [String]) throws -> (process: Process, input: Pipe, output: Pipe) {
        let (process, input, output) = (Process(), Pipe(), Pipe())
        process.executableURL = Self.helper
        process.arguments = arguments
        process.environment = ["STICKY_NOTES_HOME": home.path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        return (process, input, output)
    }

    func run(_ arguments: [String], input text: String) throws -> (status: Int32, output: String) {
        let (process, input, output) = try start(arguments)
        try input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test(arguments: ["", "not json", #"{"hook_event_name":"Stop","session_id":"nope"}"#,
                      #"{"hook_event_name":"Stop","session_id":"11111111-1111-4111-8111-111111111111","cwd":"/w"}"#])
    func hooksAlwaysSucceedAndPrintNothing(input: String) throws {
        let result = try run(["hook", "codex"], input: input)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    var log: String {
        get throws { try String(contentsOf: home.appending(path: "helper.log"), encoding: .utf8) }
    }

    /// Sends one message to a running server and waits for its one-line reply.
    func ask(_ server: (process: Process, input: Pipe, output: Pipe), _ method: String,
             _ params: [String: Any] = [:]) throws -> String {
        // A server that has exited must fail the test, not kill the test runner.
        signal(SIGPIPE, SIG_IGN)
        var line = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": method, "params": params,
        ] as [String: Any])
        line.append(10)
        try server.input.fileHandleForWriting.write(contentsOf: line)
        var reply = Data()
        while !reply.contains(10) {
            let chunk = server.output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            reply.append(chunk)
        }
        return String(decoding: reply, as: UTF8.self)
    }

    func addItem(_ server: (process: Process, input: Pipe, output: Pipe)) throws -> String {
        try ask(server, "tools/call", ["name": "add_item", "arguments": [
            "kind": "review", "title": "Probe", "folder": "/w",
        ]])
    }

    func stop(_ server: (process: Process, input: Pipe, output: Pipe)) throws {
        try server.input.fileHandleForWriting.close()
        server.process.waitUntilExit()
    }

    /// A recorded event, with only the given values changed.
    func recorded(_ name: String, _ changes: [String: Any] = [:]) throws -> String {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name).json")
        let event = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let data = try JSONSerialization.data(withJSONObject: event.merging(changes) { $1 })
        return String(decoding: data, as: UTF8.self)
    }

    @Test(arguments: ["claude", "codex"])
    func aWholeChat(agent: String) throws {
        let server = try start(["mcp", agent])
        let reply = try addItem(server)
        try stop(server)
        let id = String(try #require(reply.firstMatch(of: /sticky-notes-item:([0-9a-f-]{36})/)).1)

        let added = try recorded("\(agent)/item-added")
        let session = String(try #require(added.firstMatch(of: /"session_id":"([^"]+)"/)).1)
        let event = added.replacing("33333333-3333-4333-8333-333333333333", with: id)
        #expect(try run(["hook", agent], input: event).status == 0)
        let store = try Store(folder: home)
        #expect(try store.visibleItems().map(\.chatID) == [session])
        #expect(try store.visibleItems().map(\.id) == [id])

        _ = try run(["hook", agent], input: try recorded("\(agent)/prompt", ["session_id": session]))
        #expect(try store.visibleItems().isEmpty)
        #expect(try store.items(folder: "/Users/me/project").map(\.state) == [.cleared])
    }

    @Test func aDamagedNoteIsReportedUntilItIsReplaced() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let database = home.appending(path: "items.sqlite")
        try Data((0..<4_096).map { _ in UInt8.random(in: 0...255) }).write(to: database)

        let server = try start(["mcp", "claude"])
        #expect(try ask(server, "initialize").contains("sticky-notes"))
        #expect(try ask(server, "tools/list").contains("add_item"))
        let failed = try addItem(server)
        #expect(failed.contains(#""isError":true"#))
        #expect(failed.contains("The note could not be opened"))

        try FileManager.default.removeItem(at: database)
        #expect(try addItem(server).contains(#""isError":false"#))
        try stop(server)
        #expect(try log.contains("cleanup skipped"))
        #expect(try log.contains("mcp claude add_item: "))
    }

    @Test func hookGivesUpAfterTwoSeconds() throws {
        let started = Date()
        let (process, input, output) = try start(["hook", "claude"])
        process.waitUntilExit()
        let elapsed = Date().timeIntervalSince(started)
        try input.fileHandleForWriting.close()
        #expect(process.terminationStatus == 0)
        #expect(elapsed >= 1.5)
        #expect(elapsed < 4)
        #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }

    /// A pipe that is never written to stands in for a transcript that takes too long to search.
    @Test func aPromptIsSavedEvenIfFindingTheNameTakesTooLong() throws {
        let store = try Store(folder: home)
        let id = try store.add(Draft(kind: .question, title: "Send it?"), agent: .claude, folder: "/w")
        let session = "11111111-1111-4111-8111-111111111111"
        try store.attach(itemID: id, to: #require(Chat(agent: .claude, id: session, folder: "/w")))
        let pipe = home.appending(path: "transcript").path
        #expect(mkfifo(pipe, 0o600) == 0)

        let event = #"{"hook_event_name":"UserPromptSubmit","session_id":"\#(session)","transcript_path":"\#(pipe)"}"#
        let result = try run(["hook", "claude"], input: event)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
        #expect(try store.visibleItems().isEmpty)
        #expect(try log.contains("hook claude UserPromptSubmit: stopped after 2 seconds"))
    }

    @Test func theLogNamesOnlyKnownEvents() throws {
        _ = try run(["hook", "claude"], input: #"{"hook_event_name":"Stop","session_id":"x"}"#)
        _ = try run(["hook", "claude"], input: #"{"hook_event_name":"SECRET\n2030 forged","session_id":"x"}"#)
        #expect(try log.contains("hook claude Stop: "))
        #expect(try log.contains("hook claude unknown event: "))
        #expect(try !log.contains("SECRET"))
        #expect(try !log.contains("forged"))
    }

    @Test func logNeverContainsMessageText() throws {
        _ = try run(["hook", "claude"], input: #"{"hook_event_name":"Stop","session_id":"x","last_assistant_message":"SECRET"}"#)
        let log = try String(contentsOf: home.appending(path: "helper.log"), encoding: .utf8)
        #expect(log.contains("valid session ID"))
        #expect(!log.contains("SECRET"))
    }

    @Test func tenHelpersWritingAtOnceLoseNothing() throws {
        let helpers = try (0..<10).map { _ in try start(["mcp", "codex"]) }
        for (index, helper) in helpers.enumerated() {
            for number in 0..<20 {
                let line = #"{"jsonrpc":"2.0","id":\#(number),"method":"tools/call","params":{"name":"add_item","arguments":{"kind":"todo","title":"\#(index)-\#(number)","folder":"/w"}}}"#
                try helper.input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
            }
        }
        for helper in helpers {
            try helper.input.fileHandleForWriting.close()
            let output = String(decoding: helper.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            helper.process.waitUntilExit()
            #expect(!output.contains(#""isError":true"#))
        }
        #expect(try Store(folder: home).items(folder: "/w").count == 200)
    }

    @Test func hookSucceedsWhenItsInputCannotBeRead() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let process = Process()
        let output = Pipe()
        process.executableURL = Self.helper
        process.arguments = ["hook", "codex"]
        process.environment = ["STICKY_NOTES_HOME": home.path]
        let descriptor = open(home.path, O_RDONLY)
        #expect(descriptor >= 0)
        process.standardInput = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(data.isEmpty)
        let log = try String(contentsOf: home.appending(path: "helper.log"), encoding: .utf8)
        #expect(log.contains("hook codex"))
    }

    @Test func serverStartsWhileTheNoteIsBusy() throws {
        _ = try Store(folder: home)
        var database: OpaquePointer?
        #expect(sqlite3_open(home.appending(path: "items.sqlite").path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        #expect(sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
        defer { _ = sqlite3_exec(database, "ROLLBACK", nil, nil, nil) }

        let (process, input, output) = try start(["mcp", "codex"])
        defer {
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
        }
        let line = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
        try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))

        var reply = Data()
        while !reply.contains(10) {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            reply.append(chunk)
        }
        #expect(String(decoding: reply, as: UTF8.self).contains(#""protocolVersion":"2025-11-25""#))
    }
}
