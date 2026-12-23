import Foundation

public enum ChatName {
    /// Claude Code writes the session's name into its transcript. The format is undocumented,
    /// so anything unexpected returns nil and the caller uses `fallback`.
    public static func fromClaudeTranscript(at path: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        // Names repeat through the file, so the end is enough even for a very long chat.
        let tail: UInt64 = 256 * 1024
        guard let size = try? file.seekToEnd(), (try? file.seek(toOffset: size > tail ? size - tail : 0)) != nil,
              let data = try? file.readToEnd() else { return nil }
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  record["type"] as? String == "custom-title",
                  let title = record["customTitle"] as? String, !title.isEmpty else { continue }
            return title.singleLine.limited(to: 80)
        }
        return nil
    }

    public static func fallback(folder: String, prompt: String) -> String {
        "\(URL(filePath: folder).lastPathComponent): \(prompt.singleLine.limited(to: 40))"
    }
}
