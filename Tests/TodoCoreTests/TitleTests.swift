import Foundation
import Testing
@testable import TodoCore

struct TitleTests {
    @Test(arguments: [
        ("The new home page is live at [site.app](https://site.app/), with your headline, the slogan, the waiting list and the new privacy paragraph.",
         "The new home page is live at site.app, with your headline, the slogan…"),
        ("The waiting list fix is built and saved on this computer, but it isn't live and nothing has been pushed.",
         "The waiting list fix is built and saved on this computer…"),
        ("All five points are in [pull request 50](https://github.com/me/site/pull/50) and tested. Nothing is live.",
         "All five points are in pull request 50 and tested"),
        ("The enquiry went to a third mailbox: **me@example.com**. The website sends it there.",
         "The enquiry went to a third mailbox: me@example.com"),
        ("Done! ✅ The login works again.", "The login works again"),
        ("## Summary\n\nHere's what I changed:\n\n- **Login:** `check_user` no longer fails.", "Login: check_user no longer fails"),
        ("```\nnpm test\n```\n| a | b |\n1. [x] Renamed the app", "Renamed the app"),
        ("Version 2.1 is out, e.g. for Dana.", "Version 2.1 is out, e.g. for Dana"),
        ("Should I publish it?", "Should I publish it?"),
    ])
    func aMessageIsNamedAfterTheFirstThingItSays(message: String, title: String) {
        #expect(Title.summary(of: message) == title)
    }

    @Test(arguments: ["", "Done.", "**All set!** 🎉", "## Summary\n---\n", "```\ncode\n```"])
    func aMessageThatSaysNothingHasNoTitle(message: String) {
        #expect(Title.summary(of: message) == nil)
        #expect(Draft.review(of: message).title == "Finished working")
    }

    @Test func aLongMessageIsNamedQuicklyAndFits() {
        let clock = ContinuousClock()
        for message in [String(repeating: "[", count: 200_000), String(repeating: "word ", count: 50_000),
                        String(repeating: "a", count: 200_000), String(repeating: "**_`", count: 50_000)] {
            var title: String?
            let time = clock.measure { title = Title.summary(of: message) }
            #expect(time < .seconds(1))
            #expect((title?.count ?? 0) <= 80)
        }
    }

    @Test(arguments: [
        ("Bash", ["command": "npm test"], "Run “npm test”?"),
        ("Bash", ["command": "cd \"/w/my site\" && git push origin main"], "Run “git push origin main”?"),
        ("Bash", ["command": "# clean\nrm -rf build\nnpm run build"], "Run “rm -rf build …”?"),
        ("Edit", ["file_path": "/w/site/login.swift"], "Change login.swift?"),
        ("Read", ["file_path": "/w/site/.env"], "Read .env?"),
        ("WebFetch", ["url": "https://example.com/a?b=c"], "Open example.com?"),
        ("mcp__gmail__send_message", [:], "Allow “send message (gmail)”?"),
        ("mcp__2928974b-3763-4c8a-bbbd-0aee1a86e378__create_post", [:], "Allow “create post”?"),
        ("Bash", [:], "Allow Bash?"), ("Edit", ["file_path": " "], "Allow Edit?"), ("apply_patch", [:], "Change files?"),
    ] as [(String, [String: String], String)])
    func aRequestSaysWhatItIsFor(tool: String, input: [String: String], title: String) {
        #expect(Title.request(for: tool, input).title == title)
    }

    /// The title must not make a long command look shorter than it is, and the details have all of it.
    @Test func aCutCommandSaysSo() {
        let command = "echo " + String(repeating: "x", count: 100) + "; rm -rf ~/Documents"
        let request = Title.request(for: "Bash", ["command": command])
        #expect(request.title.hasSuffix("…”?") && request.title.count <= 80)
        #expect(request.details == command)
        let described = Title.request(for: "Bash", ["command": command, "description": "Clean up the documents"])
        #expect(described.title == "Allow “Clean up the documents”?")
        #expect(described.details == "Clean up the documents\n\n" + command)
    }

    @Test(arguments: ["export API_KEY=abcdef123456", "curl -H \"Authorization: Bearer abcdef123456\" https://a.com",
                      "login --password abcdef123456", "git clone https://me:abcdef123456@github.com/a/b",
                      "echo sk-abcdef123456", "echo '{\"token\": \"abcdef123456\"}'"])
    func plainSecretsAreLeftOut(command: String) {
        let request = Title.request(for: "Bash", ["command": command])
        #expect(!request.title.contains("abcdef123456"))
        #expect(request.details?.contains("abcdef123456") == false)
        #expect(request.details?.contains("•••") == true)
    }
}

struct ProjectTests {
    let folder: String

    init() throws {
        folder = URL(filePath: NSTemporaryDirectory()).appending(path: "project-\(UUID().uuidString)").path
        try make("My Site/.git/worktrees/fix")
        try make("My Site/packages/deck")
        try make("My Site/inner/.git")
    }

    func make(_ path: String, _ text: String? = nil) throws {
        let url = URL(filePath: folder).appending(path: path)
        let parent = text == nil ? url : url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try text?.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func aSubfolderBelongsToItsRepository() {
        #expect(Project.name(of: folder + "/My Site") == "My Site")
        #expect(Project.name(of: folder + "/My Site/packages/deck") == "My Site")
        #expect(Project.name(of: folder + "/My Site/inner") == "inner")
    }

    @Test func aWorktreeBelongsToTheMainFolder() throws {
        try make("elsewhere/fix/.git", "gitdir: \(folder)/My Site/.git/worktrees/fix\n")
        try make("near/.git", "gitdir: ../My Site/.git/worktrees/fix\n")
        try make("bare/.git", "gitdir: \(folder)/shop.git/worktrees/bare\n")
        try make("hidden/one/.git", "gitdir: \(folder)/hidden/.bare/worktrees/one\n")
        try make("module/.git", "gitdir: ../My Site/.git/modules/module\n")
        #expect(Project.name(of: folder + "/elsewhere/fix") == "My Site")
        #expect(Project.name(of: folder + "/near") == "My Site")
        #expect(Project.name(of: folder + "/bare") == "shop")
        #expect(Project.name(of: folder + "/hidden/one") == "hidden")
        #expect(Project.name(of: folder + "/module") == "module")
    }

    @Test func withoutARepositoryTheFolderNamesIt() {
        #expect(Project.name(of: "/w/site/") == "site")
        #expect(Project.name(of: "/w/site/.claude/worktrees/app-gaps/src") == "site")
        #expect(Project.name(of: "/w/local_26774192-2f3d-43cd-919c-f9fe67730264") == nil)
        #expect(Project.name(of: "") == nil)
        #expect(Project.name(of: "/") == nil)
        #expect(Project.name(of: NSHomeDirectory()) == nil)
    }

    /// A worktree is often deleted while its last review still waits.
    @Test func theNameStaysWhenTheFolderIsGone() throws {
        let note = try Note()
        let chat = try #require(Chat(agent: .claude, id: UUID().uuidString, folder: folder + "/My Site/packages/deck"))
        try note.store.add(Draft(kind: .review, title: "Hook"), chat: chat)
        let id = try note.store.add(Draft(kind: .todo, title: "Tool"), agent: .claude, folder: "/w/other")
        try note.store.attach(itemID: id, to: chat)
        try FileManager.default.removeItem(atPath: folder)
        #expect(try note.store.visibleItems().map(\.project) == ["My Site", "My Site"])
    }
}
