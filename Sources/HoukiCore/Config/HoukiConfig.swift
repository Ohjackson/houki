import Foundation

/// How a module acts on its plan.
public enum CleanupMode: String, Codable, Sendable, CaseIterable {
    /// Only show the plan. Nothing is ever removed. This is the default for every module.
    case preview
    /// Remove items only when the user presses Clean (in the app, a notification, or `houki apply`).
    case confirm
    /// Remove items automatically on each scheduled run.
    case auto
}

/// The contents of `config.json`. Every field has a default, so older or partial files still load.
public struct HoukiConfig: Codable, Sendable, Equatable {
    public var version: Int
    /// Folders that contain git repositories (searched up to `worktrees.searchDepth` levels deep).
    public var projectRoots: [String]
    /// Items Houki must never remove.
    public var exclusions: Exclusions
    public var modules: ModulesConfig

    public init(
        version: Int = 1,
        projectRoots: [String] = [],
        exclusions: Exclusions = Exclusions(),
        modules: ModulesConfig = ModulesConfig()
    ) {
        self.version = version
        self.projectRoots = projectRoots
        self.exclusions = exclusions
        self.modules = modules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(.version, default: 1)
        projectRoots = try c.decode(.projectRoots, default: [])
        exclusions = try c.decode(.exclusions, default: Exclusions())
        modules = try c.decode(.modules, default: ModulesConfig())
    }
}

public struct Exclusions: Codable, Sendable, Equatable {
    /// Simulator UDIDs to keep.
    public var simulators: [String]
    /// Worktree folders to keep (exact paths or parent folders; `~` is allowed).
    public var paths: [String]
    /// Runtime identifiers (e.g. `com.apple.CoreSimulator.SimRuntime.iOS-27-2`) or versions (`iOS 27.2`) to keep.
    public var runtimes: [String]

    public init(simulators: [String] = [], paths: [String] = [], runtimes: [String] = []) {
        self.simulators = simulators
        self.paths = paths
        self.runtimes = runtimes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        simulators = try c.decode(.simulators, default: [])
        paths = try c.decode(.paths, default: [])
        runtimes = try c.decode(.runtimes, default: [])
    }
}

public struct ModulesConfig: Codable, Sendable, Equatable {
    public var simulators: SimulatorSettings
    public var worktrees: WorktreeSettings
    public var disk: DiskSettings

    public init(
        simulators: SimulatorSettings = SimulatorSettings(),
        worktrees: WorktreeSettings = WorktreeSettings(),
        disk: DiskSettings = DiskSettings()
    ) {
        self.simulators = simulators
        self.worktrees = worktrees
        self.disk = disk
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        simulators = try c.decode(.simulators, default: SimulatorSettings())
        worktrees = try c.decode(.worktrees, default: WorktreeSettings())
        disk = try c.decode(.disk, default: DiskSettings())
    }
}

/// Settings shared by every module.
public struct ModuleState: Sendable, Equatable {
    public var enabled: Bool
    public var mode: CleanupMode
}

extension HoukiConfig {
    public func state(of module: String) -> ModuleState? {
        switch module {
        case ModuleID.simulators: return ModuleState(enabled: modules.simulators.enabled, mode: modules.simulators.mode)
        case ModuleID.worktrees: return ModuleState(enabled: modules.worktrees.enabled, mode: modules.worktrees.mode)
        case ModuleID.disk: return ModuleState(enabled: modules.disk.enabled, mode: modules.disk.mode)
        default: return nil
        }
    }

    public mutating func setMode(_ mode: CleanupMode, for module: String) throws {
        switch module {
        case ModuleID.simulators: modules.simulators.mode = mode
        case ModuleID.worktrees: modules.worktrees.mode = mode
        case ModuleID.disk: modules.disk.mode = mode
        default: throw HoukiError.unknownModule(module)
        }
    }

    public mutating func setEnabled(_ enabled: Bool, for module: String) throws {
        switch module {
        case ModuleID.simulators: modules.simulators.enabled = enabled
        case ModuleID.worktrees: modules.worktrees.enabled = enabled
        case ModuleID.disk: modules.disk.enabled = enabled
        default: throw HoukiError.unknownModule(module)
        }
    }
}

public enum ModuleID {
    public static let simulators = "simulators"
    public static let worktrees = "worktrees"
    public static let disk = "disk"
}
