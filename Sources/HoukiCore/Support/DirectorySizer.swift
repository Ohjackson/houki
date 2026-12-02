import Foundation

/// Measures directory sizes with `du`, which is much faster than walking the tree in Swift.
public struct DirectorySizer: Sendable {
    public let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    /// Returns the allocated size of each path in bytes. Paths `du` cannot read are left out.
    public func sizes(of paths: [String], timeout: TimeInterval = 900) -> [String: Int64] {
        guard !paths.isEmpty else { return [:] }
        // `du` exits non-zero when some files are unreadable but still prints totals.
        guard let result = try? runner.run(["du", "-sk", "-x"] + paths, timeout: timeout) else { return [:] }
        return Self.parse(result.stdout)
    }

    public func size(of path: String) -> Int64 {
        sizes(of: [path])[PathUtil.standardize(path)] ?? 0
    }

    static func parse(_ output: String) -> [String: Int64] {
        var sizes: [String: Int64] = [:]
        for line in output.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t"),
                  let kilobytes = Int64(line[..<tab].trimmingCharacters(in: .whitespaces))
            else { continue }
            let path = PathUtil.standardize(String(line[line.index(after: tab)...]))
            sizes[path] = kilobytes * 1024
        }
        return sizes
    }
}
