import Foundation

/// Options for a single run.
public struct RunOptions: Sendable {
    /// Extra project roots for this run only (CLI `--root`). Not saved to the config.
    public var extraRoots: [String]
    /// Measure folder sizes now if a snapshot is due. Can be slow on a large home folder.
    public var allowSizeSnapshot: Bool
    /// Measure folder sizes now even if a snapshot is not due.
    public var forceSizeSnapshot: Bool

    public init(extraRoots: [String] = [], allowSizeSnapshot: Bool = false, forceSizeSnapshot: Bool = false) {
        self.extraRoots = extraRoots
        self.allowSizeSnapshot = allowSizeSnapshot
        self.forceSizeSnapshot = forceSizeSnapshot
    }
}

/// Everything a module needs for one run. Expensive queries (simctl, lsof) are cached for the run.
public final class HoukiContext: @unchecked Sendable {
    public let config: HoukiConfig
    public let runner: CommandRunner
    public let fileSystem: FileSystem
    public let paths: HoukiPaths
    public let options: RunOptions
    private let clock: @Sendable () -> Date

    private let lock = NSLock()
    private var cachedProcesses: ProcessSnapshot?
    private var cachedCommandNames: Set<String>?
    private var cachedSimctl: SimctlSnapshot?

    public init(
        config: HoukiConfig,
        runner: CommandRunner,
        fileSystem: FileSystem,
        paths: HoukiPaths,
        options: RunOptions = RunOptions(),
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = config
        self.runner = runner
        self.fileSystem = fileSystem
        self.paths = paths
        self.options = options
        self.clock = clock
    }

    public var now: Date { clock() }

    /// Running processes and the folders they use (one `lsof` + one `ps` per run).
    /// `lsof` is only run when a module needs to know which folders are in use.
    public func processes() throws -> ProcessSnapshot {
        lock.lock()
        defer { lock.unlock() }
        if let cachedProcesses { return cachedProcesses }
        let names = try cachedCommandNames ?? ProcessSnapshot.loadCommandNames(runner: runner)
        cachedCommandNames = names
        let snapshot = try ProcessSnapshot.load(runner: runner, commandNames: names)
        cachedProcesses = snapshot
        return snapshot
    }

    /// Executable names of running processes (one `ps` per run), without the slower `lsof`.
    public func runningCommands() throws -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        if let cachedCommandNames { return cachedCommandNames }
        let names = try cachedProcesses?.commandNames ?? ProcessSnapshot.loadCommandNames(runner: runner)
        cachedCommandNames = names
        return names
    }

    /// Simulator devices, runtimes and device types.
    public func simctl() throws -> SimctlSnapshot {
        lock.lock()
        defer { lock.unlock() }
        if let cachedSimctl { return cachedSimctl }
        let snapshot = try SimctlSnapshot.load(runner: runner)
        cachedSimctl = snapshot
        return snapshot
    }

    /// Forget cached state so the next query sees the current system.
    public func invalidate() {
        lock.lock()
        cachedProcesses = nil
        cachedCommandNames = nil
        cachedSimctl = nil
        lock.unlock()
    }

    /// Configured project roots plus this run's extra roots, expanded and de-duplicated.
    public var projectRoots: [String] {
        var seen = Set<String>()
        return (config.projectRoots + options.extraRoots)
            .map { fileSystem.expand($0) }
            .filter { seen.insert($0).inserted }
    }

    public func isExcludedPath(_ path: String) -> Bool {
        config.exclusions.paths.contains { PathUtil.isInside(path, root: fileSystem.expand($0)) }
    }
}
