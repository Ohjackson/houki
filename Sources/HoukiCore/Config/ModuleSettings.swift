import Foundation

public struct SimulatorSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var mode: CleanupMode
    /// Days a temporary simulator must stay shut down before it is removed.
    public var staleDays: Double
    /// Name prefix of the simulators Houki keeps, e.g. "Houki " → "Houki iPhone".
    public var keeperPrefix: String
    /// UDIDs of existing simulators to use as keepers instead of creating new ones. They are never removed.
    public var designatedKeepers: [String]
    /// Remove runtimes that are older than the newest runtime of the same platform.
    public var deleteOldRuntimes: Bool
    /// Remove simulators whose runtime is gone (`simctl delete unavailable`).
    public var deleteUnavailable: Bool
    /// Which simulators to keep on the newest runtime of each platform.
    public var keepers: [KeeperRule]

    public init(
        enabled: Bool = true,
        mode: CleanupMode = .preview,
        staleDays: Double = 1,
        keeperPrefix: String = "Houki ",
        designatedKeepers: [String] = [],
        deleteOldRuntimes: Bool = true,
        deleteUnavailable: Bool = true,
        keepers: [KeeperRule] = KeeperRule.defaults
    ) {
        self.enabled = enabled
        self.mode = mode
        self.staleDays = staleDays
        self.keeperPrefix = keeperPrefix
        self.designatedKeepers = designatedKeepers
        self.deleteOldRuntimes = deleteOldRuntimes
        self.deleteUnavailable = deleteUnavailable
        self.keepers = keepers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(.enabled, default: true)
        mode = try c.decode(.mode, default: .preview)
        staleDays = try c.decode(.staleDays, default: 1)
        keeperPrefix = try c.decode(.keeperPrefix, default: "Houki ")
        designatedKeepers = try c.decode(.designatedKeepers, default: [])
        deleteOldRuntimes = try c.decode(.deleteOldRuntimes, default: true)
        deleteUnavailable = try c.decode(.deleteUnavailable, default: true)
        keepers = try c.decode(.keepers, default: KeeperRule.defaults)
    }
}

/// One simulator to keep on the newest runtime of a platform.
public struct KeeperRule: Codable, Sendable, Equatable, Identifiable {
    /// Role name, also used as the device name after the prefix ("iPhone" → "Houki iPhone").
    public var role: String
    /// Runtime platform as reported by simctl: "iOS", "watchOS", "tvOS", "visionOS".
    public var platform: String
    /// Device type product family: "iPhone", "iPad", "Apple Watch", ...
    public var productFamily: String
    /// Regular expressions matched against device type names, in priority order.
    /// The newest device type matching the first pattern that matches anything wins.
    /// If no pattern matches, the newest device type of the family is used.
    public var preferredDeviceTypes: [String]
    /// Role of the keeper to pair with (watches pair with an iPhone).
    public var pairWith: String?

    public var id: String { role }

    public init(role: String, platform: String, productFamily: String, preferredDeviceTypes: [String], pairWith: String? = nil) {
        self.role = role
        self.platform = platform
        self.productFamily = productFamily
        self.preferredDeviceTypes = preferredDeviceTypes
        self.pairWith = pairWith
    }

    public static let defaults: [KeeperRule] = [
        KeeperRule(role: "iPhone", platform: "iOS", productFamily: "iPhone",
                   preferredDeviceTypes: [#"^iPhone \d+ Pro$"#, #"^iPhone \d+$"#]),
        KeeperRule(role: "iPad", platform: "iOS", productFamily: "iPad",
                   preferredDeviceTypes: [#"^iPad Pro 13-inch \(M\d+\)$"#, #"^iPad Pro 13-inch"#]),
        KeeperRule(role: "Apple Watch", platform: "watchOS", productFamily: "Apple Watch",
                   preferredDeviceTypes: [#"^Apple Watch Ultra"#, #"^Apple Watch Series"#], pairWith: "iPhone"),
    ]
}

public struct WorktreeSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var mode: CleanupMode
    /// Days since the worktree was last modified before it can be removed.
    public var idleDays: Double
    /// Base branch candidates in order. The first that exists in a repository is used.
    public var baseBranches: [String]
    /// How deep below each project root to look for repositories (0 = the root itself).
    public var searchDepth: Int
    /// Show simulators whose name ends with the same number as the worktree folder.
    public var showRelatedSimulators: Bool

    public init(
        enabled: Bool = true,
        mode: CleanupMode = .preview,
        idleDays: Double = 1,
        baseBranches: [String] = ["main", "master"],
        searchDepth: Int = 2,
        showRelatedSimulators: Bool = true
    ) {
        self.enabled = enabled
        self.mode = mode
        self.idleDays = idleDays
        self.baseBranches = baseBranches
        self.searchDepth = searchDepth
        self.showRelatedSimulators = showRelatedSimulators
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(.enabled, default: true)
        mode = try c.decode(.mode, default: .preview)
        idleDays = try c.decode(.idleDays, default: 1)
        baseBranches = try c.decode(.baseBranches, default: ["main", "master"])
        searchDepth = try c.decode(.searchDepth, default: 2)
        showRelatedSimulators = try c.decode(.showRelatedSimulators, default: true)
    }
}

public struct DiskSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    /// Kept for a uniform config shape. The disk module never removes anything.
    public var mode: CleanupMode
    /// Below this many free bytes the disk is in the warning state.
    public var warnBytes: Int64
    /// Below this many free bytes the disk is in the critical state.
    public var criticalBytes: Int64
    /// Folders whose children are measured once a day. Empty = the home folder and every project root.
    public var sizeTargets: [String]
    /// How many levels below each target to measure (1 = direct children).
    public var sizeDepth: Int
    /// Hours between folder-size snapshots.
    public var snapshotIntervalHours: Double
    /// How many of the fastest-growing folders to show.
    public var topGrowthCount: Int

    public init(
        enabled: Bool = true,
        mode: CleanupMode = .preview,
        warnBytes: Int64 = 100_000_000_000,
        criticalBytes: Int64 = 30_000_000_000,
        sizeTargets: [String] = [],
        sizeDepth: Int = 1,
        snapshotIntervalHours: Double = 24,
        topGrowthCount: Int = 5
    ) {
        self.enabled = enabled
        self.mode = mode
        self.warnBytes = warnBytes
        self.criticalBytes = criticalBytes
        self.sizeTargets = sizeTargets
        self.sizeDepth = sizeDepth
        self.snapshotIntervalHours = snapshotIntervalHours
        self.topGrowthCount = topGrowthCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(.enabled, default: true)
        mode = try c.decode(.mode, default: .preview)
        warnBytes = try c.decode(.warnBytes, default: 100_000_000_000)
        criticalBytes = try c.decode(.criticalBytes, default: 30_000_000_000)
        sizeTargets = try c.decode(.sizeTargets, default: [])
        sizeDepth = try c.decode(.sizeDepth, default: 1)
        snapshotIntervalHours = try c.decode(.snapshotIntervalHours, default: 24)
        topGrowthCount = try c.decode(.topGrowthCount, default: 5)
    }
}
