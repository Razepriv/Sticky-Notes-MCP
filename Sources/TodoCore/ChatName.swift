import Foundation

public enum ChatName {
    /// Claude Code writes the session's name into its transcript. The format is undocumented,
    /// so anything unexpected returns nil and the caller uses `fallback`.
    public static func fromClaudeTranscript(at path: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return nil }
        // Titles are usually near the end, but one line can be very long, so the search widens
        // (4x each time, capped at 64 MB) until a title is found or the file is exhausted.
        // It reads through FileHandle, not a memory map, because Claude Code may still be writing.
        let marker = Data("custom-title".utf8)
        let limit: UInt64 = 64 * 1024 * 1024
        var window: UInt64 = 256 * 1024
        while true {
            let start = size > window ? size - window : 0
            guard (try? file.seek(toOffset: start)) != nil,
                  let data = try? file.readToEnd() else { return nil }
            for line in data.split(separator: UInt8(ascii: "\n")).reversed() where line.range(of: marker) != nil {
                guard let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      record["type"] as? String == "custom-title",
                      let title = record["customTitle"] as? String, !title.isEmpty else { continue }
                return title.singleLine.limited(to: 80)
            }
            if start == 0 || window >= limit { return nil }
            window = min(window * 4, limit)
        }
    }

    public static func fallback(folder: String, prompt: String) -> String {
        "\(URL(filePath: folder).lastPathComponent): \(prompt.singleLine.limited(to: 40))"
    }
}
