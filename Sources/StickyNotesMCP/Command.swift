import Foundation
import Synchronization
import TodoCore

/// A program to run, with its arguments kept separate so that no shell reads them.
struct Command: Equatable, Sendable {
    struct Failure: Error, CustomStringConvertible { let description: String }

    var executable: URL
    var arguments: [String]
    var folder: URL?
    var searchPath: String
    /// Added to the app's own environment. A nil value removes that variable.
    var environment: [String: String?] = [:]

    /// Runs the program and returns what it printed. Throws if it fails, takes longer than `limit`,
    /// or the task is cancelled. In the last two cases everything the program started is stopped first,
    /// and the throw comes only once none of it is left.
    func run(limit: TimeInterval) async throws -> String {
        try Task.checkCancellation()
        // A file, not a pipe: something the program leaves running could keep a pipe open for ever.
        let output = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw Failure(description: "cannot write a temporary file") }
        defer { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var variables = ProcessInfo.processInfo.environment.merging(["PATH": searchPath]) { $1 }
        for (name, value) in environment { variables[name] = value }
        process.environment = variables
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = FileHandle.nullDevice

        let stopping = DispatchGroup()
        let wasStopped = Mutex(false)
        let stop: @Sendable () -> Void = {
            // Only a running program has a group to stop. The group is entered under the same lock that
            // marks the run as stopped, so a run that reads `wasStopped` also waits for the stopping.
            wasStopped.withLock { stopped in
                guard !stopped, process.isRunning else { return }
                stopped = true
                let group = process.processIdentifier
                DispatchQueue.global().async(group: stopping) { Self.stopGroup(group) }
            }
        }
        let status = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Int32, any Error>) in
                process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    done.resume(throwing: error)
                    return
                }
                if Task.isCancelled { stop() }
                DispatchQueue.global().asyncAfter(deadline: .now() + limit) { stop() }
            }
        } onCancel: {
            stop()
        }
        if wasStopped.withLock({ $0 }) {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                stopping.notify(queue: .global()) { done.resume() }
            }
            throw Failure(description: "stopped")
        }
        guard status == 0 else { throw Failure(description: "exit code \(status)") }
        return String(decoding: try Data(contentsOf: output), as: UTF8.self)
    }

    /// Stops every process in the group: a polite stop first, then a kill if any is still there after 3 seconds.
    /// Returns once the group is empty. Foundation makes each program the leader of its own group, so the
    /// program's ID is the group's ID. A negative ID signals the group; `group` is never 0 or less here.
    private static func stopGroup(_ group: pid_t) {
        kill(-group, SIGTERM)
        if waitForGroup(group, seconds: 3) { return }
        kill(-group, SIGKILL)
        _ = waitForGroup(group, seconds: 5)
    }

    /// Polls every 50 ms. Any answer but 0 from `kill` means nobody is left, including EPERM for zombies on macOS.
    private static func waitForGroup(_ group: pid_t, seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while kill(-group, 0) == 0 {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return true
    }
}
