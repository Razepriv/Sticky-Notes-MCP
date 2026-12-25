import Foundation

/// What the user calls the project a folder belongs to. An agent often works in a subfolder or in a Git worktree,
/// whose own name says little.
public enum Project {
    /// Looks for the Git repository around the folder. Nil for the home folder, which is no project.
    /// Only the helper calls this: macOS would ask the user before the app may look into some folders.
    public static func name(of folder: String) -> String? {
        let folder = folder.folderPath
        guard folder.hasPrefix("/") else { return nameFromPath(folder) }
        let home = NSHomeDirectory()
        var path = folder
        // The home folder can be a repository too, for settings, but it is not the project of everything in it.
        while path != "/", path != home {
            if let root = repository(at: path) { return lastName(root) }
            path = (path as NSString).deletingLastPathComponent
        }
        return nameFromPath(folder)
    }

    /// What the path alone tells, for a folder that is gone or was never looked at.
    static func nameFromPath(_ folder: String) -> String? {
        let path = folder.firstRange(of: "/.claude/worktrees/").map { String(folder[..<$0.lowerBound]) } ?? folder
        return path == NSHomeDirectory() ? nil : lastName(path)
    }

    /// The main folder of the repository whose top is `path`, or nil if there is none.
    private static func repository(at path: String) -> String? {
        let git = path + "/.git"
        let type = (try? FileManager.default.attributesOfItem(atPath: git))?[.type] as? FileAttributeType
        if type == .typeDirectory { return path }
        // A worktree has a file instead: "gitdir: /work/site/.git/worktrees/fix". So has a submodule, without
        // "worktrees", and that is a project of its own.
        guard type == .typeRegular, let file = FileHandle(forReadingAtPath: git) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 4_096) else { return nil }
        guard let match = String(decoding: data, as: UTF8.self).firstMatch(of: /^gitdir: (.+)\/worktrees\/[^\/\n]+/) else { return path }
        let main = String(match.1)
        let url = URL(filePath: main, relativeTo: URL(filePath: path, directoryHint: .isDirectory)).standardizedFileURL
        // A bare repository is either hidden next to its worktrees, or carries the name itself: "site.git".
        if url.lastPathComponent.hasPrefix(".") { return url.deletingLastPathComponent().path }
        return url.pathExtension == "git" ? url.deletingPathExtension().path : url.path
    }

    private static func lastName(_ path: String) -> String? {
        guard let name = path.split(separator: "/").last.map({ String($0).cleanedLine(to: 80) }), name.isVisible else { return nil }
        // Programs name their own folders after an ID, which tells the user nothing.
        return name.contains(/[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}/) ? nil : name
    }
}
