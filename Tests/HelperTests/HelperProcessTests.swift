import Foundation
import SQLite3
import Testing
import TodoCore

private final class BundleMarker {}

/// Runs the built helper as an agent would.
struct HelperProcessTests {
    let home = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")

    /// SwiftPM builds the helper next to the test bundle.
    static let helper = Bundle(for: BundleMarker.self).bundleURL
        .deletingLastPathComponent().appending(path: "todo-note")

    func start(_ arguments: [String]) throws -> (process: Process, input: Pipe, output: Pipe) {
        let (process, input, output) = (Process(), Pipe(), Pipe())
        process.executableURL = Self.helper
        process.arguments = arguments
        process.environment = ["TODO_NOTE_HOME": home.path]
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

    @Test func hookGivesUpAfterTwoSeconds() throws {
        let started = Date()
        let (process, input, _) = try start(["hook", "claude"])
        process.waitUntilExit()
        try input.fileHandleForWriting.close()
        #expect(process.terminationStatus == 0)
        #expect(Date().timeIntervalSince(started) < 4)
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
        process.environment = ["TODO_NOTE_HOME": home.path]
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
