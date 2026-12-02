import Foundation

/// What an action does. Modules define their own kinds; the built-in ones are listed below.
public struct ActionKind: RawRepresentable, Codable, Sendable, Hashable, CustomStringConvertible {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    public static let createSimulator = ActionKind("create-simulator")
    public static let pairSimulators = ActionKind("pair-simulators")
    public static let deleteSimulator = ActionKind("delete-simulator")
    public static let deleteUnavailable = ActionKind("delete-unavailable")
    public static let deleteRuntime = ActionKind("delete-runtime")
    public static let removeWorktree = ActionKind("remove-worktree")
    public static let pruneWorktrees = ActionKind("prune-worktrees")
    public static let reviewWorktree = ActionKind("review-worktree")

    /// True for actions that free space by removing something.
    public var isRemoval: Bool {
        [.deleteSimulator, .deleteUnavailable, .deleteRuntime, .removeWorktree, .pruneWorktrees].contains(self)
    }
}

/// One step of a plan.
public struct PlanAction: Codable, Sendable, Hashable, Identifiable {
    /// Stable key used to match the approved plan against a freshly computed one.
    public var id: String
    public var module: String
    public var kind: ActionKind
    /// What the action targets, for display (e.g. "Demo-12 (iPhone 17, iOS 27.2)").
    public var title: String
    /// Why it is in the plan.
    public var reason: String
    /// Bytes this action frees (0 for actions that add something).
    public var bytes: Int64
    /// Shown for the user to look at, but never executed by any mode.
    public var requiresReview: Bool
    /// Summarizes the state the decision was based on. If it changes before apply, the action is skipped.
    public var fingerprint: String
    /// Values the module needs to execute the action.
    public var parameters: [String: String]
    /// Related items shown alongside (e.g. simulators that match a worktree's number).
    public var related: [String]
    /// Execution order inside a module (lower first).
    public var order: Int

    public init(
        id: String,
        module: String,
        kind: ActionKind,
        title: String,
        reason: String,
        bytes: Int64 = 0,
        requiresReview: Bool = false,
        fingerprint: String = "",
        parameters: [String: String] = [:],
        related: [String] = [],
        order: Int = 0
    ) {
        self.id = id
        self.module = module
        self.kind = kind
        self.title = title
        self.reason = reason
        self.bytes = bytes
        self.requiresReview = requiresReview
        self.fingerprint = fingerprint
        self.parameters = parameters
        self.related = related
        self.order = order
    }
}

/// Something a module looked at and decided to leave alone, with the reason.
public struct KeptItem: Codable, Sendable, Hashable {
    public var title: String
    public var reason: String

    public init(title: String, reason: String) {
        self.title = title
        self.reason = reason
    }
}

/// The output of the plan stage. Computing it never changes anything.
public struct ModulePlan: Codable, Sendable {
    public var module: String
    public var generatedAt: Date
    public var actions: [PlanAction]
    public var kept: [KeptItem]
    public var notes: [String]
    /// When set, apply skips this module for this run (e.g. `xcodebuild` is running).
    public var blockedReason: String?
    /// A one-line headline for notifications, e.g. "iOS 27.3 installed".
    public var headline: String?
    public var simulators: SimulatorReport?
    public var disk: DiskReport?

    public init(
        module: String,
        generatedAt: Date,
        actions: [PlanAction] = [],
        kept: [KeptItem] = [],
        notes: [String] = [],
        blockedReason: String? = nil,
        headline: String? = nil,
        simulators: SimulatorReport? = nil,
        disk: DiskReport? = nil
    ) {
        self.module = module
        self.generatedAt = generatedAt
        self.actions = actions.sorted { ($0.order, $0.title) < ($1.order, $1.title) }
        self.kept = kept
        self.notes = notes
        self.blockedReason = blockedReason
        self.headline = headline
        self.simulators = simulators
        self.disk = disk
    }

    /// Actions that Clean / auto mode may run.
    public var executableActions: [PlanAction] { actions.filter { !$0.requiresReview } }
    public var reviewActions: [PlanAction] { actions.filter(\.requiresReview) }
    public var reclaimableBytes: Int64 { executableActions.reduce(0) { $0 + $1.bytes } }
    public var hasWork: Bool { !executableActions.isEmpty }

    /// Identifies the set of pending actions, used to notice when a plan is new.
    public var signature: String {
        executableActions.map { "\($0.id)#\($0.fingerprint)" }.sorted().joined(separator: "|")
    }
}

/// The output of the scan stage: everything the module detected.
public struct ModuleScan: Codable, Sendable {
    public var module: String
    public var generatedAt: Date
    public var items: [ScanItem]
    public var notes: [String]

    public init(module: String, generatedAt: Date, items: [ScanItem], notes: [String] = []) {
        self.module = module
        self.generatedAt = generatedAt
        self.items = items
        self.notes = notes
    }
}

public struct ScanItem: Codable, Sendable, Hashable {
    public var name: String
    public var detail: String
    public var status: String
    public var bytes: Int64?

    public init(name: String, detail: String, status: String, bytes: Int64? = nil) {
        self.name = name
        self.detail = detail
        self.status = status
        self.bytes = bytes
    }
}

/// What happened when one action ran.
public struct ExecutionOutcome: Sendable, Equatable {
    public var result: ActionResult
    public var bytes: Int64
    public var message: String?

    public init(result: ActionResult, bytes: Int64, message: String? = nil) {
        self.result = result
        self.bytes = bytes
        self.message = message
    }

    public static func ok(_ bytes: Int64, _ message: String? = nil) -> ExecutionOutcome {
        ExecutionOutcome(result: .ok, bytes: bytes, message: message)
    }

    public static func skipped(_ message: String) -> ExecutionOutcome {
        ExecutionOutcome(result: .skipped, bytes: 0, message: message)
    }
}

/// The result of applying a plan.
public struct ApplyReport: Sendable {
    public var module: String
    public var entries: [HistoryEntry]

    public var freedBytes: Int64 { entries.filter { $0.result == .ok }.reduce(0) { $0 + $1.bytes } }
    public var succeeded: Int { entries.filter { $0.result == .ok }.count }
    public var failed: Int { entries.filter { $0.result == .failed }.count }
    public var skipped: Int { entries.filter { $0.result == .skipped }.count }
}
