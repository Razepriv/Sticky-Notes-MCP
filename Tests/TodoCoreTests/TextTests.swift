import Foundation
import Testing
@testable import TodoCore

struct TextTests {
    @Test func removesControlCharactersButKeepsNewlinesAndTabs() {
        let draft = Draft(kind: .todo, title: "a\u{0}b\u{1B}c\u{7F}d\u{9F}e",
                          question: "1\n2\t3\r\n4\u{8}", details: "x\u{0}y", prompt: "p\u{1B}q")
        #expect(draft.title == "abcde")
        #expect(draft.question == "1\n2\t3\n4")
        #expect(draft.details == "xy")
        #expect(draft.prompt == "pq")
    }

    @Test(arguments: ["\u{061C}", "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}",
                      "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"])
    func removesCharactersThatChangeTheTextDirection(mark: String) {
        let draft = Draft(kind: .todo, title: "a\(mark)b", question: "c\(mark)d")
        #expect(draft.title == "ab")
        #expect(draft.question == "cd")
    }

    @Test func keepsEmojiJoiners() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(Draft(kind: .todo, title: family).title == family)
    }

    @Test func removesBeforeCountingTheLimit() {
        let text = String(repeating: "a\u{202E}", count: 80)
        #expect(Draft(kind: .todo, title: text).title == String(repeating: "a", count: 80))
    }

    @Test func allowsSixteenBytesPerCharacter() {
        let heavy = "a" + String(repeating: "\u{301}", count: 20)  // 1 character, 41 bytes
        let title = Draft(kind: .todo, title: String(repeating: heavy, count: 80)).title
        #expect(title.utf8.count <= 80 * 16)
        #expect(title.hasSuffix("…"))
        // Whole characters only.
        #expect(title.dropLast().allSatisfy { String($0).utf8.count == 41 })
        #expect(title.dropLast().count == (80 * 16 - 3) / 41)
    }

    @Test func cutsInsideACharacterOnlyWhenItIsLargerThanTheWholeAllowance() {
        let huge = "a" + String(repeating: "\u{301}", count: 5_000)
        let title = Draft(kind: .todo, title: huge).title
        #expect(title.utf8.count <= 80 * 16)
        #expect(title.utf8.count > 80 * 16 - 4)
        #expect(title.hasSuffix("…"))
    }

    @Test(arguments: ["/tmp/a.md", "/Users/me/My Files/é.txt", "https://example.com/a?b=1",
                      "HTTPS://example.com", "/" + String(repeating: "a", count: 1_999)])
    func keepsGoodLinks(link: String) {
        #expect(Draft(kind: .todo, title: "x", link: link).link == link)
    }

    @Test(arguments: ["", "relative/path", "~/a.md", "http://example.com", "https://", "https:///path",
                      "https:example.com", "file:///tmp/a", "javascript:alert(1)", "/tmp/a\nb", "/tmp/a\tb",
                      "/tmp/\u{202E}txt.exe", "https://exa\u{0}mple.com",
                      "/" + String(repeating: "a", count: 2_000)])
    func dropsOtherLinks(link: String) {
        #expect(Draft(kind: .todo, title: "x", link: link).link == nil)
    }

    @Test func treatsAFolderTheSameWithOrWithoutASlash() throws {
        #expect(Chat(agent: .claude, id: chatA.id, folder: "/w/site//")?.folder == "/w/site")
        #expect(Chat(agent: .claude, id: chatA.id, folder: "/")?.folder == "/")
        #expect(Chat(agent: .claude, id: chatA.id, folder: "/w/\u{202E}si\u{0}te/")?.folder == "/w/site")

        let note = try Note()
        _ = try note.store.add(Draft(kind: .todo, title: "One"), agent: .claude, folder: "/w/site/")
        #expect(try note.store.items(folder: "/w/site").map(\.folder) == ["/w/site"])
        #expect(try note.store.items(folder: "/w/site//").count == 1)
    }

    @Test func limitsAFolderTo1024Bytes() throws {
        let long = "/" + String(repeating: "é", count: 2_000)
        let folder = try #require(Chat(agent: .claude, id: chatA.id, folder: long)?.folder)
        #expect(folder.utf8.count <= 1_024)
        #expect(folder.hasSuffix("…"))
        #expect(Chat(agent: .claude, id: chatA.id, folder: folder)?.folder == folder)

        let note = try Note()
        _ = try note.store.add(Draft(kind: .todo, title: "One"), agent: .claude, folder: long)
        #expect(try note.store.items(folder: long).map(\.folder) == [folder])
    }

    @Test(arguments: ["", "   ", "\n\t", "\u{200B}\u{200D}\u{FEFF}", "\u{202E}\u{0}", "\u{2028}"])
    func knowsWhenNothingIsVisible(text: String) {
        #expect(!text.isVisible)
    }

    @Test func removesManySlashesQuickly() {
        let started = Date()
        let folder = "/w" + String(repeating: "/", count: 200_000)
        #expect(Chat(agent: .claude, id: chatA.id, folder: folder)?.folder == "/w")
        #expect(Chat(agent: .claude, id: chatA.id, folder: String(repeating: "/", count: 200_000))?.folder == "/")
        #expect(Date().timeIntervalSince(started) < 2)
    }
}
