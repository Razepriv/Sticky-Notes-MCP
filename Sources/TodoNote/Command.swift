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
    var environment: [String: String] = [:]

    /// Runs the program and returns what it printed. Throws if it fails, takes longer than `limit`,
    /// or the task is cancelled. In the last two cases it is stopped first, with everything it started.
    func run(limit: TimeInterval) async throws -> String {
        // A file, not a pipe: something the program leaves running could keep a pipe open for ever.
        let output = FileManager.default.temporaryDirectory.appending(path: "todo-note-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw Failure(description: "cannot write a temporary file") }
        defer { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment
            .merging(["PATH": searchPath]) { $1 }.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = FileHandle.nullDevice

        let wasStopped = Mutex(false)
        let stop: @Sendable () -> Void = {
            wasStopped.withLock { $0 = true }
            Self.stop(process)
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
                DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if process.isRunning { stop() } }
            }
        } onCancel: {
            stop()
        }
        if wasStopped.withLock({ $0 }) { throw Failure(description: "stopped") }
        guard status == 0 else { throw Failure(description: "exit code \(status)") }
        return String(decoding: try Data(contentsOf: output), as: UTF8.self)
    }

    /// Asks the program and its children to stop, and insists after 3 seconds.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        let id = process.processIdentifier
        signal(id, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { signal(id, SIGKILL) } }
    }

    private static func signal(_ id: pid_t, _ signal: Int32) {
        // Foundation starts each program in its own process group. Without one, only the program is signalled.
        if getpgid(id) == id { kill(-id, signal) } else { kill(id, signal) }
    }
}
