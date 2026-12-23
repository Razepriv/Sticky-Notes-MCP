import Foundation
import Testing
@testable import TodoCore

struct ChatNameTests {
    func transcript(_ lines: [String]) throws -> String {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        return file.path
    }

    @Test func readsTheLatestName() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"Old name"}"#,
            #"{"type":"custom-title","customTitle":"Landing page"}"#,
            #"{"type":"user","message":"hi"}"#,
        ])
        #expect(ChatName.fromClaudeTranscript(at: path) == "Landing page")
    }

    @Test func readsTheNameAtTheEndOfAVeryLongTranscript() throws {
        let filler = String(repeating: "x", count: 400_000)
        let path = try transcript([filler, #"{"type":"custom-title","customTitle":"Late"}"#])
        #expect(ChatName.fromClaudeTranscript(at: path) == "Late")
    }

    @Test func returnsNothingForMissingOrUnexpectedFiles() throws {
        #expect(ChatName.fromClaudeTranscript(at: "/does/not/exist") == nil)
        #expect(ChatName.fromClaudeTranscript(at: try transcript(["garbage", "{}"])) == nil)
    }

    @Test func fallsBackToFolderAndPrompt() {
        #expect(ChatName.fallback(folder: "/work/site", prompt: "Fix  the\nlogin") == "site: Fix the login")
    }
}
