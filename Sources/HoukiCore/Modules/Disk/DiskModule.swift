import Foundation

public enum DiskLevel: Int, Codable, Sendable, Comparable, CaseIterable {
    case ok = 0
    case warning = 1
    case critical = 2

    public static func < (lhs: DiskLevel, rhs: DiskLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct FolderGrowth: Codable, Sendable, Equatable {
    public var path: String
    public var bytes: Int64
    public var growth: Int64

    public init(path: String, bytes: Int64, growth: Int64) {
        self.path = path
        self.bytes = bytes
        self.growth = growth
    }
}

public struct DiskReport: Codable, Sendable, Equatable {
    public var capacity: VolumeCapacity?
    public var level: DiskLevel
    public var warnBytes: Int64
    public var criticalBytes: Int64
    public var topGrowth: [FolderGrowth]
    public var lastSnapshot: Date?
}

/// One line of `sizes.jsonl`.
public struct SizeSnapshot: Codable, Sendable, Equatable {
    public var time: Date
    public var sizes: [String: Int64]

    public init(time: Date, sizes: [String: Int64]) {
        self.time = time
        self.sizes = sizes
    }
}

public enum DiskRules {
    public static func level(available: Int64, settings: DiskSettings) -> DiskLevel {
        if available < settings.criticalBytes { return .critical }
        if available < settings.warnBytes { return .warning }
        return .ok
    }

    /// Notify only when the state gets worse.
    public static func shouldNotify(previous: DiskLevel?, current: DiskLevel) -> Bool {
        current > (previous ?? .ok)
    }

    public static func isSnapshotDue(_ snapshots: [SizeSnapshot], now: Date, intervalHours: Double) -> Bool {
        guard let last = snapshots.map(\.time).max() else { return true }
        return now.timeIntervalSince(last) >= intervalHours * 3600
    }

    /// Folders that grew the most between the newest snapshot and the newest one at least 12 hours older
    /// (with daily snapshots: the last 24 hours).
    public static func topGrowth(_ snapshots: [SizeSnapshot], count: Int) -> [FolderGrowth] {
        let sorted = snapshots.sorted { $0.time < $1.time }
        guard let latest = sorted.last,
              let baseline = sorted.last(where: { latest.time.timeIntervalSince($0.time) >= 12 * 3600 })
        else { return [] }
        return latest.sizes.compactMap { path, size -> FolderGrowth? in
            guard let before = baseline.sizes[path], size > before else { return nil }
            return FolderGrowth(path: path, bytes: size, growth: size - before)
        }
        .sorted { ($0.growth, $1.path) > ($1.growth, $0.path) }
        .prefix(count)
        .map { $0 }
    }
}

/// Watches free space and records folder sizes. Never removes anything.
public struct DiskModule: CleanupModule {
    public let id = ModuleID.disk
    public let displayName = "Disk"

    public init() {}

    public func plan(_ context: HoukiContext) throws -> ModulePlan {
        let report = try makeReport(context)
        var notes: [String] = []
        var headline: String?
        if let capacity = report.capacity {
            switch report.level {
            case .ok:
                break
            case .warning:
                headline = "Low disk space: \(ByteFormat.string(capacity.available)) free"
                notes.append("Free space is below \(ByteFormat.string(report.warnBytes)).")
            case .critical:
                headline = "Disk almost full: \(ByteFormat.string(capacity.available)) free"
                notes.append("Free space is below \(ByteFormat.string(report.criticalBytes)).")
            }
        } else {
            notes.append("Could not read free space.")
        }
        if report.lastSnapshot == nil {
            notes.append("No folder-size snapshot yet; growth is shown after two daily snapshots.")
        }
        return ModulePlan(module: id, generatedAt: context.now, notes: notes, headline: headline, disk: report)
    }

    public func scan(_ context: HoukiContext) throws -> ModuleScan {
        let report = try makeReport(context)
        var items: [ScanItem] = []
        if let capacity = report.capacity {
            items.append(ScanItem(name: "Free space", detail: "of \(ByteFormat.string(capacity.total))",
                                  status: "\(report.level)", bytes: capacity.available))
        }
        items += report.topGrowth.map {
            ScanItem(name: context.fileSystem.abbreviate($0.path), detail: "now \(ByteFormat.string($0.bytes))",
                     status: "grew \(ByteFormat.string($0.growth))", bytes: $0.growth)
        }
        return ModuleScan(module: id, generatedAt: context.now, items: items)
    }

    public func execute(_ action: PlanAction, in context: HoukiContext) throws -> ExecutionOutcome {
        .skipped("The disk module never removes anything")
    }

    func makeReport(_ context: HoukiContext) throws -> DiskReport {
        let settings = context.config.modules.disk
        let capacity = context.fileSystem.volumeCapacity(at: context.fileSystem.homeDirectory)
        let store = SizeStore(url: context.paths.sizes)
        var snapshots = store.read()
        let due = DiskRules.isSnapshotDue(snapshots, now: context.now, intervalHours: settings.snapshotIntervalHours)
        if context.options.forceSizeSnapshot || (context.options.allowSizeSnapshot && due) {
            let snapshot = takeSnapshot(context)
            try store.append(snapshot)
            snapshots.append(snapshot)
        }
        return DiskReport(
            capacity: capacity,
            level: capacity.map { DiskRules.level(available: $0.available, settings: settings) } ?? .ok,
            warnBytes: settings.warnBytes,
            criticalBytes: settings.criticalBytes,
            topGrowth: DiskRules.topGrowth(snapshots, count: settings.topGrowthCount),
            lastSnapshot: snapshots.map(\.time).max()
        )
    }

    /// Folders to measure: children (to `sizeDepth`) of each target.
    func sizeTargets(_ context: HoukiContext) -> [[String]] {
        let settings = context.config.modules.disk
        let fs = context.fileSystem
        let targets = settings.sizeTargets.isEmpty
            ? [fs.expand("~")] + context.projectRoots
            : settings.sizeTargets.map { fs.expand($0) }
        return targets.map { target in
            var level = [target]
            for _ in 0..<max(1, settings.sizeDepth) {
                level = level.flatMap { dir in
                    fs.contentsOfDirectory(dir)
                        .map { PathUtil.join(dir, $0) }
                        .filter { fs.isDirectory($0) }
                }
            }
            return level
        }
    }

    func takeSnapshot(_ context: HoukiContext) -> SizeSnapshot {
        let sizer = DirectorySizer(runner: context.runner)
        var sizes: [String: Int64] = [:]
        // One `du` per target so nested targets (a project root inside home) are measured independently.
        for group in sizeTargets(context) where !group.isEmpty {
            sizes.merge(sizer.sizes(of: group)) { _, new in new }
        }
        return SizeSnapshot(time: context.now, sizes: sizes)
    }
}

public struct SizeStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func read() -> [SizeSnapshot] {
        JSONLines.read(url)
    }

    public func append(_ snapshot: SizeSnapshot) throws {
        var data = try JSON.encoder().encode(snapshot)
        data.append(0x0A)
        try JSONLines.append(data, to: url)
    }
}
