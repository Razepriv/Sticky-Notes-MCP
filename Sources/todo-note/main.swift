import Foundation
import TodoCore

// TODO_NOTE_HOME moves the data and log into one folder, so tests never touch the real note.
let home = ProcessInfo.processInfo.environment["TODO_NOTE_HOME"].map { URL(filePath: $0) }
let library = URL.libraryDirectory
let dataFolder = home ?? library.appending(path: "Application Support/TodoNote")
let log = Log(file: (home ?? library.appending(path: "Logs/TodoNote")).appending(path: "helper.log"))

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, let mode = arguments.first, let agent = arguments.last.flatMap(Agent.init),
      ["mcp", "hook"].contains(mode) else {
    FileHandle.standardError.write(Data("usage: todo-note mcp|hook claude|codex\n".utf8))
    exit(64)
}

if mode == "hook" {
    // A hook must never hold up or fail the agent: it gives up after 2 seconds and always succeeds.
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
        log.write("hook \(agent.rawValue): stopped after 2 seconds")
        _exit(0)
    }
    do {
        let input = try FileHandle.standardInput.readToEnd() ?? Data()
        try HookHandler(store: Store(folder: dataFolder), agent: agent).handle(input)
    } catch {
        log.write("hook \(agent.rawValue): \(error)")
    }
    exit(0)
}

do {
    let store = try Store(folder: dataFolder)
    do {
        try store.deleteOldItems()
    } catch {
        // Cleanup can wait for the next start; the agent still needs its answers now.
        log.write("mcp \(agent.rawValue): cleanup skipped: \(error)")
    }
    let server = MCPServer(store: store, agent: agent)
    while let line = readLine() {
        guard let reply = server.respond(to: line) else { continue }
        FileHandle.standardOutput.write(Data((reply + "\n").utf8))
    }
} catch {
    log.write("mcp \(agent.rawValue): \(error)")
    exit(1)
}
