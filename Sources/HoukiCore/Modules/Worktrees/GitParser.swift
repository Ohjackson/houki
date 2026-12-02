import Foundation

/// One entry of `git worktree list --porcelain`.
public struct WorktreeEntry: Sendable, Equatable {
    public var path: String
    public var head: String?
    /// Short branch name, nil when detached.
    public var branch: String?
    public var isBare = false
    public var isLocked = false
    public var isPrunable = false

    public init(path: String, head: String? = nil, branch: String? = nil) {
        self.path = path
        self.head = head
        self.branch = branch
    }
}

public enum GitParser {
    /// Parses `git worktree list --porcelain`. The first entry is the main worktree.
    public static func worktrees(_ output: String) -> [WorktreeEntry] {
        var entries: [WorktreeEntry] = []
        var current: WorktreeEntry?
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.isEmpty {
                if let entry = current { entries.append(entry) }
                current = nil
                continue
            }
            let (key, value) = split(line)
            switch key {
            case "worktree":
                if let entry = current { entries.append(entry) }
                current = WorktreeEntry(path: PathUtil.standardize(value))
            case "HEAD":
                current?.head = value
            case "branch":
                current?.branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst("refs/heads/".count)) : value
            case "bare":
                current?.isBare = true
            case "locked":
                current?.isLocked = true
            case "prunable":
                current?.isPrunable = true
            default:
                break
            }
        }
        if let entry = current { entries.append(entry) }
        return entries
    }

    /// `git cherry <base> <head>` prints `-` for commits whose change is already in base and `+` otherwise.
    /// The branch counts as merged when there is no `+` line.
    public static func cherryAllApplied(_ output: String) -> Bool {
        !output.split(separator: "\n").contains { $0.hasPrefix("+") }
    }

    /// Reads the `gitdir:` line of a linked worktree's `.git` file.
    public static func gitDir(fromDotGitFile contents: String, worktreePath: String) -> String? {
        guard let line = contents.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") }) else { return nil }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        if path.hasPrefix("/") { return PathUtil.standardize(path) }
        return PathUtil.standardize((URL(fileURLWithPath: worktreePath).appendingPathComponent(path).standardizedFileURL.path))
    }

    /// Trailing number of a folder name ("feature-107" → "107").
    public static func trailingNumber(_ name: String) -> String? {
        let digits = name.reversed().prefix { $0.isNumber }
        return digits.isEmpty ? nil : String(digits.reversed())
    }

    /// True when a simulator name ends with `number` as a separate number ("XX-107" matches 107, "XX-1107" does not).
    public static func nameEndsWithNumber(_ name: String, _ number: String) -> Bool {
        guard name.hasSuffix(number) else { return false }
        let before = name.dropLast(number.count)
        return before.last.map { !$0.isNumber } ?? true
    }

    private static func split(_ line: String) -> (String, String) {
        guard let space = line.firstIndex(of: " ") else { return (line, "") }
        return (String(line[..<space]), String(line[line.index(after: space)...]))
    }
}
