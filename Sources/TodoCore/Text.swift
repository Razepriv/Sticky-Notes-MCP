import Foundation

/// Cleaning for text from agents, which is untrusted.
extension String {
    /// Removes hidden characters, then shortens to `limit` characters and 16 bytes for each.
    func cleaned(to limit: Int) -> String {
        removingHiddenCharacters.limited(to: limit, bytes: limit * 16)
    }

    func cleanedLine(to limit: Int) -> String {
        singleLine.removingHiddenCharacters.singleLine.limited(to: limit, bytes: limit * 16)
    }

    public var isVisible: Bool {
        unicodeScalars.contains {
            let properties = $0.properties
            return !properties.isWhitespace && !properties.isDefaultIgnorableCodePoint
                && properties.generalCategory != .control && properties.generalCategory != .format
        }
    }

    /// Trailing slashes go, so `/w/site/` and `/w/site` are one folder.
    var folderPath: String {
        var path = removingHiddenCharacters
        // One pass from the end: dropping one slash at a time takes quadratic time.
        if let last = path.lastIndex(where: { $0 != "/" }) {
            path = String(path[...last])
        } else if !path.isEmpty {
            path = "/"
        }
        return path.limited(to: 1_024, bytes: 1_024)
    }

    /// Nil unless this is an absolute file path or an https address.
    var safeLink: String? {
        guard count <= 2_000, utf8.count <= 2_000 * 16, !unicodeScalars.contains(where: \.isHidden) else { return nil }
        if hasPrefix("/") { return self }
        guard let url = URL(string: self), url.scheme?.lowercased() == "https",
              url.host()?.isEmpty == false else { return nil }
        return self
    }

    var singleLine: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private var removingHiddenCharacters: String {
        String(String.UnicodeScalarView(unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !$0.isHidden }))
    }

    /// Cuts between characters, except inside one that alone is larger than `bytes`.
    private func limited(to limit: Int, bytes: Int) -> String {
        if count <= limit && utf8.count <= bytes { return self }
        var result = ""
        var room = bytes - "…".utf8.count
        for character in prefix(limit - 1) {
            let size = character.utf8.count
            guard size <= room else {
                if size > bytes {
                    for scalar in character.unicodeScalars {
                        room -= scalar.utf8.count
                        if room < 0 { break }
                        result.unicodeScalars.append(scalar)
                    }
                }
                break
            }
            result.append(character)
            room -= size
        }
        return result + "…"
    }
}

private extension Unicode.Scalar {
    /// Control characters, and the ones that change the direction of text.
    var isHidden: Bool {
        if properties.generalCategory == .control { return true }
        switch value {
        case 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: return true
        default: return false
        }
    }
}
