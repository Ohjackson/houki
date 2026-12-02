import Foundation

/// A cleanup rule set. Every module goes through the same four stages:
///
/// 1. **scan** – detect the items the module cares about.
/// 2. **plan** – decide what to remove, why, and how much space it frees. Changes nothing.
/// 3. **apply** – run the plan. The engine recomputes the plan first and skips anything that changed.
/// 4. **log** – the engine records every executed action in `history.jsonl`.
///
/// To add a module, implement this protocol and add it to `Houki.builtInModules`
/// (or pass it to `Houki.init(modules:)`).
public protocol CleanupModule: Sendable {
    /// Stable identifier used in the config, the CLI (`--module`), and the history.
    var id: String { get }
    var displayName: String { get }

    func scan(_ context: HoukiContext) throws -> ModuleScan
    func plan(_ context: HoukiContext) throws -> ModulePlan
    /// Runs one action. Called only for actions that are still present, unchanged, in a fresh plan.
    func execute(_ action: PlanAction, in context: HoukiContext) throws -> ExecutionOutcome
}
