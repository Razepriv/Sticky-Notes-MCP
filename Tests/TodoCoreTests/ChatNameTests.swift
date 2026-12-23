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

    @Test func findsATitleFollowedByMoreThanTheFirstWindow() throws {
        // The title is first; several MB of other lines follow, including one line longer than 256 KB.
        let big = String(repeating: "x", count: 300_000)
        var lines = [#"{"type":"custom-title","customTitle":"Early"}"#]
        lines += Array(repeating: String(repeating: "y", count: 100_000), count: 10)
        lines.append(big)
        lines += Array(repeating: String(repeating: "z", count: 100_000), count: 10)
        let path = try transcript(lines)
        #expect(ChatName.fromClaudeTranscript(at: path) == "Early")
    }

    @Test func returnsNothingForMissingOrUnexpectedFiles() throws {
        #expect(ChatName.fromClaudeTranscript(at: "/does/not/exist") == nil)
        #expect(ChatName.fromClaudeTranscript(at: try transcript(["garbage", "{}"])) == nil)
    }

    @Test func fallsBackToFolderAndPrompt() {
        #expect(ChatName.fallback(folder: "/work/site", prompt: "Fix  the\nlogin") == "site: Fix the login")
    }

    @Test func aTitleWithNothingVisibleIsNoName() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"Old name"}"#,
            #"{"type":"custom-title","customTitle":" \u200b\u202e "}"#,
        ])
        #expect(ChatName.fromClaudeTranscript(at: path) == nil)
    }

    @Test func cleansNames() throws {
        let path = try transcript([#"{"type":"custom-title","customTitle":"Land\u202eing\u0000\npage"}"#])
        #expect(ChatName.fromClaudeTranscript(at: path) == "Landing page")
        #expect(ChatName.fallback(folder: "/work/si\u{202E}te/", prompt: "Go\u{0}") == "site: Go")
    }

    @Test(arguments: ["", "  \n", "\u{202E}"])
    func fallsBackToTheFolderAloneWithoutAPrompt(prompt: String) {
        #expect(ChatName.fallback(folder: "/work/site", prompt: prompt) == "site")
    }

    @Test func fallbackUsesWhatThereIs() {
        #expect(ChatName.fallback(folder: "", prompt: "Go") == "Go")
        #expect(ChatName.fallback(folder: "", prompt: "") == nil)
    }

    @Test func limitsNamesTo80Characters() {
        let name = ChatName.fallback(folder: "/" + String(repeating: "f", count: 200), prompt: "Go")
        #expect(name?.count == 80)
    }
}
