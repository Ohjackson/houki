import Foundation

/// Removes linked git worktrees that are merged, clean, unused and idle. Branches are kept.
public struct WorktreeModule: CleanupModule {
    public let id = ModuleID.worktrees
    public let displayName = "Worktrees"

    public init() {}

    /// Folder names never searched for repositories.
    static let skippedFolders: Set<String> = ["node_modules", "Pods", "DerivedData", "build", "Carthage"]

    struct Evaluation {
        var entry: WorktreeEntry
        var repository: String
        var status: String
        var action: PlanAction?
        var kept: KeptItem?
    }

    public func plan(_ context: HoukiContext) throws -> ModulePlan {
        let (evaluations, notes) = try evaluate(context)
        return ModulePlan(
            module: id,
            generatedAt: context.now,
            actions: evaluations.compactMap(\.action),
            kept: evaluations.compactMap(\.kept),
            notes: notes
        )
    }

    public func scan(_ context: HoukiContext) throws -> ModuleScan {
        let (evaluations, notes) = try evaluate(context)
        let items = evaluations.map {
            ScanItem(name: context.fileSystem.abbreviate($0.entry.path),
                     detail: $0.entry.branch ?? "detached \($0.entry.head?.prefix(8) ?? "")",
                     status: $0.status,
                     bytes: $0.action?.bytes)
        }
        return ModuleScan(module: id, generatedAt: context.now, items: items, notes: notes)
    }

    // MARK: - Rules

    func evaluate(_ context: HoukiContext) throws -> ([Evaluation], [String]) {
        let settings = context.config.modules.worktrees
        let roots = context.projectRoots
        var notes: [String] = []
        guard !roots.isEmpty else {
            notes.append("No project roots configured. Add one in Settings or with `houki config add-root <path>`.")
            return ([], notes)
        }

        var evaluations: [Evaluation] = []
        var seenRepositories = Set<String>()
        for repository in discoverRepositories(roots: roots, depth: settings.searchDepth, fs: context.fileSystem) {
            guard let output = try? context.runner.output(["git", "-C", repository, "worktree", "list", "--porcelain"]) else { continue }
            let entries = GitParser.worktrees(output)
            guard let main = entries.first, seenRepositories.insert(main.path).inserted else { continue }
            let linked = entries.dropFirst().filter { !$0.isBare }
            guard !linked.isEmpty else { continue }
            guard let base = baseBranch(main.path, candidates: settings.baseBranches, runner: context.runner) else {
                notes.append("\(context.fileSystem.abbreviate(main.path)): none of the base branches (\(settings.baseBranches.joined(separator: ", "))) exist")
                continue
            }

            let prunable = linked.filter(\.isPrunable)
            if !prunable.isEmpty {
                evaluations.append(Evaluation(
                    entry: prunable[0], repository: main.path, status: "missing folder",
                    action: PlanAction(
                        id: "worktrees.prune.\(main.path)",
                        module: id,
                        kind: .pruneWorktrees,
                        title: "\(context.fileSystem.abbreviate(main.path)): \(prunable.count) stale worktree record(s)",
                        reason: "Worktree folder no longer exists",
                        fingerprint: prunable.map(\.path).sorted().joined(separator: ","),
                        parameters: ["repository": main.path],
                        order: 20
                    )))
            }
            for entry in linked where !entry.isPrunable {
                evaluations.append(try evaluateWorktree(entry, repository: main.path, base: base, settings: settings, context: context))
            }
        }
        return (evaluations, notes)
    }

    func evaluateWorktree(_ entry: WorktreeEntry, repository: String, base: String,
                          settings: WorktreeSettings, context: HoukiContext) throws -> Evaluation {
        let fs = context.fileSystem
        let label = fs.abbreviate(entry.path) + (entry.branch.map { " [\($0)]" } ?? "")
        func keep(_ status: String, _ reason: String) -> Evaluation {
            Evaluation(entry: entry, repository: repository, status: status, kept: KeptItem(title: label, reason: reason))
        }

        if context.isExcludedPath(entry.path) { return keep("excluded", "In the do-not-delete list") }
        if entry.isLocked { return keep("locked", "Locked with `git worktree lock`") }

        // 1. Merged into the base branch (ancestor, or every change already applied).
        let head = entry.branch.map { "refs/heads/\($0)" } ?? entry.head ?? "HEAD"
        guard isMerged(head, into: base, repository: repository, runner: context.runner) else {
            return keep("not merged", "Not merged into \(base)")
        }
        // 3. No process uses the folder.
        if try context.processes().isInUse(entry.path) {
            return keep("in use", "A process is using this folder")
        }
        // 4. Idle long enough.
        let lastActivity = self.lastActivity(entry.path, fs: fs)
        let idle = lastActivity.map { context.now.timeIntervalSince($0) } ?? .infinity
        let idleLimit = settings.idleDays * 86_400
        if idle < idleLimit {
            return keep("recent", "Modified \(DurationFormat.string(idle)) ago (removed after \(DurationFormat.string(idleLimit)) idle)")
        }
        // 2. No uncommitted changes. Merged + unused + idle but dirty → "needs review", never removed.
        let status = (try? context.runner.output(["git", "-C", entry.path, "status", "--porcelain"])) ?? "?"
        let clean = status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let bytes = DirectorySizer(runner: context.runner).size(of: entry.path)
        let related = settings.showRelatedSimulators ? relatedSimulators(entry.path, context: context) : []
        let fingerprint = "\(entry.head ?? "")|\(Int(lastActivity?.timeIntervalSince1970 ?? 0))|\(clean)"

        if clean {
            return Evaluation(entry: entry, repository: repository, status: "remove", action: PlanAction(
                id: "worktrees.remove.\(entry.path)",
                module: id,
                kind: .removeWorktree,
                title: label,
                reason: "Merged into \(base), clean, unused for \(DurationFormat.string(idle))",
                bytes: bytes,
                fingerprint: fingerprint,
                parameters: ["repository": repository, "path": entry.path],
                related: related,
                order: 10
            ))
        }
        let changed = status.split(separator: "\n").count
        return Evaluation(entry: entry, repository: repository, status: "needs review", action: PlanAction(
            id: "worktrees.review.\(entry.path)",
            module: id,
            kind: .reviewWorktree,
            title: label,
            reason: "Merged into \(base) but has \(changed) uncommitted change(s); review by hand",
            bytes: bytes,
            requiresReview: true,
            fingerprint: fingerprint,
            parameters: ["repository": repository, "path": entry.path],
            related: related,
            order: 30
        ))
    }

    func discoverRepositories(roots: [String], depth: Int, fs: FileSystem) -> [String] {
        var found: [String] = []
        func visit(_ dir: String, level: Int) {
            if fs.fileExists(PathUtil.join(dir, ".git")) { found.append(dir) }
            guard level < depth else { return }
            for name in fs.contentsOfDirectory(dir) where !name.hasPrefix(".") && !Self.skippedFolders.contains(name) {
                let child = PathUtil.join(dir, name)
                if fs.isDirectory(child) { visit(child, level: level + 1) }
            }
        }
        for root in roots where fs.isDirectory(root) { visit(root, level: 0) }
        return found
    }

    func baseBranch(_ repository: String, candidates: [String], runner: CommandRunner) -> String? {
        candidates.first { name in
            (try? runner.run(["git", "-C", repository, "rev-parse", "--verify", "--quiet", "\(name)^{commit}"]))?.succeeded == true
        }
    }

    func isMerged(_ head: String, into base: String, repository: String, runner: CommandRunner) -> Bool {
        if let ancestor = try? runner.run(["git", "-C", repository, "merge-base", "--is-ancestor", head, base]),
           ancestor.status == 0 {
            return true
        }
        guard let cherry = try? runner.run(["git", "-C", repository, "cherry", base, head]), cherry.succeeded else { return false }
        return GitParser.cherryAllApplied(cherry.stdout)
    }

    /// Newest of the folder's mtime and the worktree's git metadata (HEAD, index, reflog).
    func lastActivity(_ path: String, fs: FileSystem) -> Date? {
        var candidates = [path, PathUtil.join(path, ".git")]
        if let dotGit = fs.readString(PathUtil.join(path, ".git")),
           let gitDir = GitParser.gitDir(fromDotGitFile: dotGit, worktreePath: path) {
            candidates += ["HEAD", "index", "logs/HEAD"].map { PathUtil.join(gitDir, $0) }
        }
        return candidates.compactMap { fs.modificationDate($0) }.max()
    }

    func relatedSimulators(_ path: String, context: HoukiContext) -> [String] {
        guard let number = GitParser.trailingNumber(PathUtil.lastComponent(path)),
              let snapshot = try? context.simctl() else { return [] }
        return snapshot.devices
            .filter { GitParser.nameEndsWithNumber($0.name, number) }
            .map { "\($0.name) (\($0.state))" }
    }

    // MARK: - Execute

    public func execute(_ action: PlanAction, in context: HoukiContext) throws -> ExecutionOutcome {
        let runner = context.runner
        switch action.kind {
        case .removeWorktree:
            guard let repository = action.parameters["repository"], let path = action.parameters["path"] else {
                return .skipped("Missing parameters")
            }
            // Re-check right before removing.
            context.invalidate()
            if try context.processes().isInUse(path) { return .skipped("A process is using this folder") }
            let status = try runner.output(["git", "-C", path, "status", "--porcelain"])
            guard status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .skipped("Uncommitted changes appeared")
            }
            let removed = try runner.run(["git", "-C", repository, "worktree", "remove", path], timeout: 600)
            if !removed.succeeded {
                // Clean worktrees with submodules or ignored build output need --force.
                _ = try runner.output(["git", "-C", repository, "worktree", "remove", "--force", path], timeout: 600)
            }
            _ = try? runner.run(["git", "-C", repository, "worktree", "prune"])
            return .ok(action.bytes)

        case .pruneWorktrees:
            guard let repository = action.parameters["repository"] else { return .skipped("Missing parameters") }
            _ = try runner.output(["git", "-C", repository, "worktree", "prune"])
            return .ok(0)

        case .reviewWorktree:
            return .skipped("Needs review; Houki never removes worktrees with uncommitted changes")

        default:
            return .skipped("Unsupported action \(action.kind)")
        }
    }
}
