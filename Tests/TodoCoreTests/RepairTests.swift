import Foundation
import Testing
@testable import TodoCore

struct RepairTests {
    private func files(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @Test func aHealthyNoteIsLeftAlone() throws {
        let note = try Note()
        try note.addFromTool(.todo, "Keep me", to: chatA)
        let (store, wasDamaged) = try Store.openReplacingDamaged(folder: note.folder)
        #expect(!wasDamaged)
        #expect(try store.visibleItems().map(\.title) == ["Keep me"])
    }

    @Test func aDamagedNoteIsSetAsideAndReplaced() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("this is not a database, but it is long enough to look like one".utf8)
            .write(to: folder.appending(path: "items.sqlite"))

        let (store, wasDamaged) = try Store.openReplacingDamaged(
            folder: folder, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        #expect(wasDamaged)
        #expect(try store.visibleItems().isEmpty)
        let set = try files(in: folder).filter { $0.contains("damaged") && $0.hasSuffix(".sqlite") }
        #expect(set == ["items-damaged-2027-01-15T080000Z.sqlite"])
        #expect(try String(contentsOf: folder.appending(path: set[0]), encoding: .utf8).hasPrefix("this is not"))
    }

    @Test func aNoteDamagedInTheMiddleIsNoticed() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let store = try Store(folder: folder)
            for number in 1...200 {
                _ = try store.add(Draft(kind: .todo, title: "Item \(number)", details: String(repeating: "x", count: 500)),
                                  agent: .claude, folder: "/work")
            }
        }
        let path = folder.appending(path: "items.sqlite")
        var bytes = try Data(contentsOf: path)
        #expect(bytes.count > 40_960)
        bytes.replaceSubrange(20_480..<36_864, with: Data(repeating: 0xA5, count: 16_384))
        try bytes.write(to: path)
        #expect(try Store.openReplacingDamaged(folder: folder).wasDamaged)
    }
}
