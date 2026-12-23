import Foundation

extension Store {
    /// Opens the note. A damaged file is set aside under another name and a new one is started.
    public static func openReplacingDamaged(
        folder: URL, now: @escaping () -> Date = Date.init
    ) throws -> (store: Store, wasDamaged: Bool) {
        do {
            let store = try Store(folder: folder, now: now)
            try store.checkFile()
            return (store, false)
        } catch let error as DatabaseError where error.isDamage {
            let stamp = now().formatted(.iso8601.timeSeparator(.omitted).dateTimeSeparator(.standard))
            // The side files go first: if another helper opens the note in between, it must not find
            // a new main file next to the old side files.
            for ending in ["-wal", "-shm", ""] {
                let file = folder.appending(path: "items.sqlite\(ending)")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                try FileManager.default.moveItem(
                    at: file, to: folder.appending(path: "items-damaged-\(stamp).sqlite\(ending)"))
            }
            return (try Store(folder: folder, now: now), true)
        }
    }

    private func checkFile() throws {
        let result = try db.run("PRAGMA quick_check(1)").first?["quick_check"]?.string ?? "no answer"
        guard result == "ok" else { throw DatabaseError(code: 11, message: result) }
    }
}
