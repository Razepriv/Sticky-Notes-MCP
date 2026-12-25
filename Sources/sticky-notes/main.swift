import Foundation
import Synchronization
import TodoCore

// STICKY_NOTES_HOME moves the data and log into one folder, so tests never touch the real note.
let home = ProcessInfo.processInfo.environment["STICKY_NOTES_HOME"].map { URL(filePath: $0) }
let library = URL.libraryDirectory
let dataFolder = home ?? library.appending(path: "Application Support/StickyNotesMCP")
let log = Log(file: (home ?? library.appending(path: "Logs/StickyNotesMCP")).appending(path: "helper.log"))

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, let mode = arguments.first, let agent = arguments.last.flatMap(Agent.init),
      ["mcp", "hook"].contains(mode) else {
    FileHandle.standardError.write(Data("usage: sticky-notes mcp|hook claude|codex\n".utf8))
    exit(64)
}

if mode == "hook" {
    let event = Mutex("unknown event")
    // A hook must never hold up or fail the agent: it gives up after 2 seconds and always succeeds.
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
        log.write("hook \(agent.rawValue) \(event.withLock { $0 }): stopped after 2 seconds")
        _exit(0)
    }
    do {
        let input = try FileHandle.standardInput.readToEnd() ?? Data()
        event.withLock { $0 = HookHandler.eventName(in: input) }
        try HookHandler(store: Store(folder: dataFolder), agent: agent).handle(input)
    } catch {
        log.write("hook \(agent.rawValue) \(event.withLock { $0 }): \(error)")
    }
    exit(0)
}

do {
    try Store(folder: dataFolder).deleteOldItems()
} catch {
    // Cleanup can wait for the next start; the agent still needs its answers now.
    log.write("mcp \(agent.rawValue): cleanup skipped: \(error)")
}
let server = MCPServer(folder: dataFolder, agent: agent, log: log)
while let line = readLine() {
    guard let reply = server.respond(to: line) else { continue }
    FileHandle.standardOutput.write(Data((reply + "\n").utf8))
}
