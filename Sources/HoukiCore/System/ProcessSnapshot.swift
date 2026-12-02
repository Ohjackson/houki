import Foundation

/// Which processes are running and which folders they use, taken once per run.
public struct ProcessSnapshot: Sendable, Equatable {
    /// Executable names (last path component) of every running process.
    public var commandNames: Set<String>
    /// Current working directories and open file paths of every process `lsof` can see.
    public var usedPaths: [String]

    public init(commandNames: Set<String>, usedPaths: [String]) {
        self.commandNames = commandNames
        self.usedPaths = usedPaths
    }

    public var isXcodebuildRunning: Bool { commandNames.contains("xcodebuild") }

    /// True when any process has its working directory or an open file inside `folder`.
    public func isInUse(_ folder: String) -> Bool {
        usedPaths.contains { PathUtil.isInside($0, root: folder) }
    }

    public static func load(runner: CommandRunner) throws -> ProcessSnapshot {
        try load(runner: runner, commandNames: loadCommandNames(runner: runner))
    }

    /// Adds the folders in use (`lsof`) to command names already read with `ps`.
    static func load(runner: CommandRunner, commandNames: Set<String>) throws -> ProcessSnapshot {
        // One system-wide `lsof` (about a second) instead of `lsof +D` per folder (minutes on big trees).
        // `lsof` exits 1 when some processes cannot be inspected; the output is still usable.
        let lsof = try runner.run(["lsof", "-n", "-P", "-F", "n"], timeout: 60)
        return ProcessSnapshot(commandNames: commandNames, usedPaths: parseLsof(lsof.stdout))
    }

    /// Executable names only (`ps`), which is enough to tell whether xcodebuild is running.
    static func loadCommandNames(runner: CommandRunner) throws -> Set<String> {
        parsePs(try runner.run(["ps", "-axo", "comm="], timeout: 30).stdout)
    }

    static func parsePs(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            return PathUtil.lastComponent(trimmed)
        })
    }

    static func parseLsof(_ output: String) -> [String] {
        var paths = Set<String>()
        for line in output.split(separator: "\n") where line.hasPrefix("n/") {
            var path = String(line.dropFirst())
            // lsof appends " (deleted)" or similar annotations for some entries.
            if let range = path.range(of: " (") { path = String(path[..<range.lowerBound]) }
            paths.insert(PathUtil.standardize(path))
        }
        return paths.sorted()
    }
}
