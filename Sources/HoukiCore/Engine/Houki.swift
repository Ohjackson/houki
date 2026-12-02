import Foundation

/// The rule engine. The CLI and the app both drive cleanup through this type.
public final class Houki: @unchecked Sendable {
    public let modules: [any CleanupModule]
    public let paths: HoukiPaths
    public let configStore: ConfigStore
    public let history: HistoryStore
    public let runner: CommandRunner
    public let fileSystem: FileSystem
    private let clock: @Sendable () -> Date

    public static var builtInModules: [any CleanupModule] {
        [SimulatorModule(), WorktreeModule(), DiskModule()]
    }

    public init(
        paths: HoukiPaths = .standard(),
        runner: CommandRunner = ProcessCommandRunner(),
        fileSystem: FileSystem = LocalFileSystem(),
        modules: [any CleanupModule] = Houki.builtInModules,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.paths = paths
        self.configStore = ConfigStore(paths: paths)
        self.history = HistoryStore(url: paths.history)
        self.runner = runner
        self.fileSystem = fileSystem
        self.modules = modules
        self.clock = clock
    }

    public func module(_ id: String) throws -> any CleanupModule {
        guard let module = modules.first(where: { $0.id == id }) else { throw HoukiError.unknownModule(id) }
        return module
    }

    public func makeContext(options: RunOptions = RunOptions()) throws -> HoukiContext {
        HoukiContext(
            config: try configStore.load(),
            runner: runner,
            fileSystem: fileSystem,
            paths: paths,
            options: options,
            clock: clock
        )
    }

    /// Modules to run: the requested one, or every enabled module.
    public func selectedModules(_ id: String?, config: HoukiConfig) throws -> [any CleanupModule] {
        if let id { return [try module(id)] }
        return modules.filter { config.state(of: $0.id)?.enabled ?? true }
    }

    // MARK: 1. scan

    public func scan(module id: String? = nil, options: RunOptions = RunOptions()) throws -> [ModuleScan] {
        let context = try makeContext(options: options)
        return try selectedModules(id, config: context.config).map { try $0.scan(context) }
    }

    // MARK: 2. plan

    public func plan(module id: String? = nil, options: RunOptions = RunOptions()) throws -> [ModulePlan] {
        let context = try makeContext(options: options)
        return try selectedModules(id, config: context.config).map { try $0.plan(context) }
    }

    // MARK: 3. apply + 4. log

    public enum Trigger: Sendable {
        /// The user pressed Clean or ran `houki apply`. Requires `confirm` or `auto` mode.
        case user
        /// A scheduled run. Requires `auto` mode.
        case automatic
    }

    /// Applies an approved plan. The plan is recomputed first; actions that disappeared or whose
    /// state changed since `approved` was computed are skipped and logged as skipped.
    @discardableResult
    public func apply(_ approved: ModulePlan, trigger: Trigger, options: RunOptions = RunOptions()) throws -> ApplyReport {
        let module = try module(approved.module)
        let context = try makeContext(options: options)
        guard let state = context.config.state(of: module.id) else { throw HoukiError.unknownModule(module.id) }
        guard state.enabled else { throw HoukiError.moduleDisabled(module.id) }
        switch (state.mode, trigger) {
        case (.preview, _): throw HoukiError.previewMode(module.id)
        case (.confirm, .automatic): throw HoukiError.notAutomatic(module.id)
        default: break
        }

        let fresh = try module.plan(context)
        var entries: [HistoryEntry] = []

        if let reason = fresh.blockedReason {
            entries.append(HistoryEntry(time: context.now, module: module.id, item: "-", action: "run",
                                        bytes: 0, result: .skipped, message: reason))
            try history.append(entries)
            return ApplyReport(module: module.id, entries: entries)
        }

        let current = Dictionary(fresh.actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for action in approved.executableActions.sorted(by: { $0.order < $1.order }) {
            let entry: HistoryEntry
            if let now = current[action.id], now.fingerprint == action.fingerprint, !now.requiresReview {
                let outcome: ExecutionOutcome
                do {
                    outcome = try module.execute(now, in: context)
                } catch {
                    outcome = ExecutionOutcome(result: .failed, bytes: 0, message: "\(error)")
                }
                entry = HistoryEntry(time: context.now, module: module.id, item: now.title, action: now.kind.rawValue,
                                     bytes: outcome.bytes, result: outcome.result, message: outcome.message)
            } else {
                entry = HistoryEntry(time: context.now, module: module.id, item: action.title, action: action.kind.rawValue,
                                     bytes: 0, result: .skipped, message: "State changed since the plan was made")
            }
            entries.append(entry)
            // Write as we go so an interrupted run still leaves a record.
            try history.append([entry])
        }
        return ApplyReport(module: module.id, entries: entries)
    }
}
