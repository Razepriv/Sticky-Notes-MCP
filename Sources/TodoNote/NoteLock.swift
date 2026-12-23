import Darwin
import Foundation

/// Lets only one copy of the app work on a note. A second copy would take the first one's running agents for
/// leftovers of a crash, and would fail their runs.
enum NoteLock {
    /// Takes the lock on `app.lock` in `folder`, and creates the folder if needed. Returns false only if another copy
    /// holds the lock. If the file cannot be opened, returns true, because the note should still open.
    /// On success the file stays open on purpose, until the app ends: the lock lasts as long as that file is open,
    /// and the system releases it when the app quits or crashes.
    static func take(in folder: URL) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let descriptor = open(folder.appending(path: "app.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return true }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return true }
        let isHeld = errno == EWOULDBLOCK
        close(descriptor)
        return !isHeld
    }
}
