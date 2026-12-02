import Foundation
@testable import HoukiCore

/// Returns recorded output for known commands and records every call. Never runs anything.
final class FakeRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: CommandResult] = [:]
    private var prefixResponses: [(String, CommandResult)] = []
    private(set) var calls: [[String]] = []

    func on(_ command: String, _ result: CommandResult) {
        lock.lock(); defer { lock.unlock() }
        responses[command] = result
    }

    func on(_ command: String, stdout: String = "", status: Int32 = 0) {
        on(command, CommandResult(status: status, stdout: stdout))
    }

    /// Matches any command starting with `prefix` when there is no exact match.
    func onPrefix(_ prefix: String, stdout: String = "", status: Int32 = 0) {
        lock.lock(); defer { lock.unlock() }
        prefixResponses.append((prefix, CommandResult(status: status, stdout: stdout)))
    }

    func run(_ arguments: [String], timeout: TimeInterval?) throws -> CommandResult {
        lock.lock(); defer { lock.unlock() }
        calls.append(arguments)
        let key = arguments.joined(separator: " ")
        if let result = responses[key] { return result }
        if let match = prefixResponses.last(where: { key.hasPrefix($0.0) }) { return match.1 }
        return CommandResult(status: 127, stdout: "", stderr: "unexpected command: \(key)")
    }

    var commandLines: [String] {
        lock.lock(); defer { lock.unlock() }
        return calls.map { $0.joined(separator: " ") }
    }

    /// Commands that would change the system.
    var destructiveCalls: [String] {
        commandLines.filter {
            $0.contains("simctl delete") || $0.contains("simctl runtime delete") || $0.contains("simctl create")
                || $0.contains("simctl pair") || $0.contains("worktree remove") || $0.contains("worktree prune")
        }
    }
}

/// In-memory file system.
final class FakeFileSystem: FileSystem, @unchecked Sendable {
    var homeDirectory = "/Users/demo"
    var directories: [String: [String]] = [:]
    var files: [String: String] = [:]
    var mtimes: [String: Date] = [:]
    var capacity: VolumeCapacity? = VolumeCapacity(available: 500_000_000_000, total: 1_000_000_000_000)

    func fileExists(_ path: String) -> Bool {
        directories[path] != nil || files[path] != nil || mtimes[path] != nil
    }

    func isDirectory(_ path: String) -> Bool { directories[path] != nil }
    func modificationDate(_ path: String) -> Date? { mtimes[path] }
    func contentsOfDirectory(_ path: String) -> [String] { directories[path] ?? [] }
    func readString(_ path: String) -> String? { files[path] }
    func volumeCapacity(at path: String) -> VolumeCapacity? { capacity }

    func addDirectory(_ path: String, children: [String] = []) {
        directories[path] = children
    }
}

let referenceNow = Date(timeIntervalSince1970: 1_800_000_000)
let day: TimeInterval = 86_400

func makeContext(
    runner: FakeRunner,
    fs: FakeFileSystem = FakeFileSystem(),
    config: HoukiConfig = HoukiConfig(),
    options: RunOptions = RunOptions(),
    now: Date = referenceNow
) -> HoukiContext {
    HoukiContext(config: config, runner: runner, fileSystem: fs, paths: HoukiPaths(directory: temporaryDirectory()),
                 options: options, clock: { now })
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("houki-tests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Registers `ps` and `lsof` output.
func stubProcesses(_ runner: FakeRunner, commands: [String] = ["/sbin/launchd", "/bin/zsh"], usedPaths: [String] = ["/"]) {
    runner.on("ps -axo comm=", stdout: commands.joined(separator: "\n") + "\n")
    let lsof = usedPaths.enumerated().map { "p\($0.offset + 100)\nfcwd\nn\($0.element)" }.joined(separator: "\n")
    runner.on("lsof -n -P -F n", stdout: lsof + "\n")
}

func json(_ object: Any) -> String {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    return String(decoding: data, as: UTF8.self)
}
