import AppKit
import TodoCore

/// The world outside the note. Tests use their own.
@MainActor
protocol Desktop {
    func isInstalled(_ appID: String) -> Bool
    func openApp(_ appID: String)
    func open(_ url: URL, with appID: String?)
    func reveal(_ file: URL)
}

struct MacDesktop: Desktop {
    func isInstalled(_ appID: String) -> Bool { location(appID) != nil }

    func openApp(_ appID: String) {
        guard let app = location(appID) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func open(_ url: URL, with appID: String?) {
        if let app = appID.flatMap(location) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func reveal(_ file: URL) { NSWorkspace.shared.activateFileViewerSelecting([file]) }

    private func location(_ appID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID)
    }
}

extension Item {
    /// Only Codex has a link to an exact chat.
    var chatLink: URL? {
        guard agent == .codex, let chat else { return nil }
        return URL(string: "codex://threads/\(chat.id)")
    }

    /// A script that continues the chat in Terminal. It deletes itself first.
    func terminalScript(claude: URL) -> String? {
        guard agent == .claude, let chat else { return nil }
        return """
            #!/bin/zsh
            rm -f -- "$0"
            cd -- \(shellQuoted(chat.folder)) && exec \(shellQuoted(claude.path)) --resume \(chat.id)

            """
    }
}
