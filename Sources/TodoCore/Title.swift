import Foundation

/// Titles the note makes itself, when an agent did not write one.
public enum Title {
    static let limit = 80

    /// What an agent's last message says first, without its formatting and without "Done!".
    static func summary(of message: String) -> String? {
        var isCode = false
        // The point of a message is near its start, and the message can be very long.
        for line in String(message.prefix(4_000)).cleaned(to: 4_000).split(whereSeparator: \.isNewline).prefix(40) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { isCode.toggle(); continue }
            if isCode || trimmed.hasPrefix("|") { continue }
            let text = plain(trimmed)
            // "Here is what I changed:" only leads to what it is about.
            if text.hasSuffix(":"), text.lowercased().hasPrefix("here") { continue }
            for sentence in sentences(in: text) where !isEmptyTalk(sentence) { return shortened(sentence) }
        }
        return nil
    }

    /// Whether a title says nothing about what it is for.
    public static func isEmptyTalk(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.joined(separator: " ")
        return words.isEmpty || emptyTalk.contains(words)
    }

    private static let emptyTalk: Set<String> = [
        "done", "all done", "all set", "finished", "all finished", "complete", "completed", "task complete", "task completed",
        "success", "ok", "okay", "yes", "sure", "great", "perfect", "got it", "good news", "ready", "all good",
        "summary", "overview", "result", "results", "update", "status", "what changed", "what i did", "changes", "review",
        "to do", "todo", "question", "task",
    ]

    /// Without list signs, heading signs, bold, links and the like. A link keeps only its words.
    static func plain(_ line: String) -> String {
        let text = line.replacing(/^(?:(?:#{1,6}|>|[-*+]|\d{1,3}[.)])\s+)+(?:\[[ xX]\]\s+)?/, with: "")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let words = (try? AttributedString(markdown: text, options: options)).map { String($0.characters) } ?? text
        return words.singleLine
    }

    private static func sentences(in text: String) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            // "✅ Fixed" starts with the word.
            let words = sentence?.drop { $0.isWhitespace || $0.unicodeScalars.first?.properties.generalCategory == .otherSymbol }
            if let words { found.append(words.trimmingCharacters(in: .whitespaces)) }
        }
        return found
    }

    /// Ends a long sentence where it pauses, or else between two words. The dots say that there is more.
    static func shortened(_ sentence: String) -> String {
        let text = sentence.hasSuffix(".") && !sentence.hasSuffix("..") ? String(sentence.dropLast()) : sentence
        guard text.count > limit else { return text }
        let start = text.prefix(limit - 1)
        let pauses = start.matches(of: /[,;:](?=\s)|\s[–—-](?=\s)|\s\(/).map(\.range.lowerBound)
        // Not after only a few words: "Both are live" does not say what is.
        let end = pauses.last { start.distance(from: start.startIndex, to: $0) >= 20 }
            ?? start.lastIndex(where: \.isWhitespace) ?? start.endIndex
        return start[..<end].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters.subtracting(.init(charactersIn: ")\"”’%")))) + "…"
    }

    // MARK: Permission requests

    /// What an agent asks to do, in the user's words, with everything it sent in the details.
    static func request(for tool: String, _ input: [String: Any]) -> Draft {
        func text(_ keys: String...) -> String? {
            for key in keys {
                let value = input[key] as? String ?? (input[key] as? [String])?.joined(separator: " ")
                if let value, value.isVisible { return value }
            }
            return nil
        }
        func draft(_ title: String, _ details: String?) -> Draft {
            let parts = [text("description"), details].compactMap(\.self)
            return Draft(kind: .permission, title: title, details: parts.isEmpty ? nil : hidingSecrets(parts.joined(separator: "\n\n")))
        }
        switch tool {
        case "apply_patch":
            return draft("Change files?", text("command", "input"))
        case "Edit", "MultiEdit", "Write", "NotebookEdit", "Read":
            guard let path = text("file_path", "notebook_path") else { break }
            return draft("\(tool == "Read" ? "Read" : "Change") \(fitting((path as NSString).lastPathComponent))?", path)
        case "WebFetch":
            guard let address = text("url"), let host = URL(string: address)?.host() else { break }
            return draft("Open \(fitting(host))?", address)
        case "WebSearch":
            guard let query = text("query") else { break }
            return draft("Search the web for “\(fitting(query))”?", nil)
        default:
            if let command = text("command", "cmd") {
                let line = headline(of: command)
                // A script says little in one line. The agent's words for it do, and the details have the script.
                if line.hasSuffix("…") || line.count > limit - 26, let purpose = text("description") {
                    return draft("Allow “\(fitting(hidingSecrets(purpose)))”?", command)
                }
                return draft("Run “\(fitting(line))”?", command)
            }
            if let name = connectorTool(tool) { return draft("Allow “\(fitting(name))”?", nil) }
        }
        return draft("Allow \(tool)?", nil)
    }

    /// The first line of a command, without a change of folder before it. Dots say that there is more.
    static func headline(of command: String) -> String {
        let whole = hidingSecrets(command).trimmingCharacters(in: .whitespacesAndNewlines)
        let text = whole.replacing(/^cd\s+(?:"[^"\n]*"|'[^'\n]*'|(?:\\.|[^\s;&|\\])+)\s*(?:&&|;|\n)\s*/, with: "")
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let first = lines.first { !$0.isEmpty && !$0.hasPrefix("#") } ?? whole.singleLine
        return lines.count > 1 && !first.hasSuffix("…") ? first + " …" : first
    }

    /// "mcp__gmail__send_message" is "send message (gmail)". Some connectors have only a number for a name.
    private static func connectorTool(_ tool: String) -> String? {
        guard let match = tool.wholeMatch(of: /mcp__(.+?)__(.+)/) else { return nil }
        let name = match.2.replacing("_", with: " "), server = String(match.1)
        return UUID(uuidString: server) == nil ? "\(name) (\(server.replacing("_", with: " ")))" : String(name)
    }

    /// Leaves room for the words around it.
    private static func fitting(_ text: String) -> String { text.cleanedLine(to: limit - 26) }

    /// The note lies open on the screen, so values that are plainly passwords or keys are left out.
    static func hidingSecrets(_ text: String) -> String {
        text.replacing(/(?i)((?:password|passwd|secret|token|api[-_]?key|access[-_]?key)["']?(?:\s*[=:]\s*|\s+)["']?|\b(?:bearer|basic)\s+)[^\s"'&;|]{6,}/) { "\($0.output.1)•••" }
            .replacing(/\b(?:sk-|ghp_|gho_|github_pat_|xox[abp]-|AKIA)[A-Za-z0-9_-]{8,}/, with: "•••")
            .replacing(/(:\/\/[^\s:\/@]+:)[^\s@\/]+@/) { "\($0.output.1)•••@" }
    }
}
