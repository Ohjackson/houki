import Foundation
import Testing
@testable import HoukiCore

@Suite("Worktree rules")
struct WorktreeRulesTests {
    let root = "/Users/demo/code"
    let repo = "/Users/demo/code/demo-app"
    let worktree = "/Users/demo/code/demo-app-work/feature-12"

    /// A repository with one linked worktree on branch `feature-12`.
    func setUp(merged: Merge = .ancestor, status: String = "", idleDays: Double = 3,
               usedPaths: [String] = ["/"]) -> (HoukiContext, FakeRunner) {
        let runner = FakeRunner()
        let fs = FakeFileSystem()
        fs.addDirectory(root, children: ["demo-app", "demo-app-work"])
        fs.addDirectory(repo, children: [".git", "Sources"])
        fs.addDirectory(repo + "/.git")
        fs.addDirectory(repo + "/Sources")
        fs.addDirectory("/Users/demo/code/demo-app-work", children: ["feature-12"])
        fs.addDirectory(worktree, children: [".git"])
        fs.files[worktree + "/.git"] = "gitdir: \(repo)/.git/worktrees/feature-12\n"
        let last = referenceNow - idleDays * day
        fs.mtimes[worktree] = last
        fs.mtimes[repo + "/.git/worktrees/feature-12/index"] = last

        runner.on("git -C \(repo) worktree list --porcelain", stdout: """
        worktree \(repo)
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/main

        worktree \(worktree)
        HEAD 2222222222222222222222222222222222222222
        branch refs/heads/feature-12

        """)
        // The worktree folder also has a .git file, so it is discovered too; it reports the same main worktree.
        runner.on("git -C \(worktree) worktree list --porcelain", stdout: "worktree \(repo)\nHEAD 1111\nbranch refs/heads/main\n\n")
        runner.on("git -C \(repo) rev-parse --verify --quiet main^{commit}", stdout: "1111\n")
        switch merged {
        case .ancestor:
            runner.on("git -C \(repo) merge-base --is-ancestor refs/heads/feature-12 main", status: 0)
        case .cherry(let output):
            runner.on("git -C \(repo) merge-base --is-ancestor refs/heads/feature-12 main", status: 1)
            runner.on("git -C \(repo) cherry main refs/heads/feature-12", stdout: output)
        }
        runner.on("git -C \(worktree) status --porcelain", stdout: status)
        runner.on("du -sk -x \(worktree)", stdout: "12000000\t\(worktree)\n")
        stubProcesses(runner, usedPaths: usedPaths)
        runner.on("xcrun simctl list runtimes -j", stdout: "{\"runtimes\":[]}")
        runner.on("xcrun simctl list devicetypes -j", stdout: "{\"devicetypes\":[]}")
        runner.on("xcrun simctl list devices -j", stdout: json(["devices": ["r": [
            ["udid": "S1", "name": "XX-12", "state": "Shutdown", "isAvailable": true],
            ["udid": "S2", "name": "XX-112", "state": "Shutdown", "isAvailable": true],
        ]]]))

        var config = HoukiConfig()
        config.projectRoots = [root]
        return (makeContext(runner: runner, fs: fs, config: config), runner)
    }

    enum Merge {
        case ancestor
        case cherry(String)
    }

    @Test("A merged, clean, unused, idle worktree is planned for removal with related simulators")
    func mergedCleanWorktree() throws {
        let (context, runner) = setUp()
        let plan = try WorktreeModule().plan(context)

        let action = try #require(plan.actions.first)
        #expect(plan.actions.count == 1)
        #expect(action.kind == .removeWorktree)
        #expect(action.parameters["path"] == worktree)
        #expect(action.bytes == 12_000_000 * 1024)
        #expect(action.related == ["XX-12 (Shutdown)"])
        #expect(runner.destructiveCalls.isEmpty)
    }

    @Test("Patch-equivalent commits (git cherry shows only -) count as merged")
    func cherryMerged() throws {
        let (context, _) = setUp(merged: .cherry("- 2222222222222222222222222222222222222222\n"))
        let plan = try WorktreeModule().plan(context)
        #expect(plan.actions.first?.kind == .removeWorktree)
    }

    @Test("A branch with unmerged commits is kept")
    func unmergedIsKept() throws {
        let (context, _) = setUp(merged: .cherry("- aaaa\n+ bbbb\n"))
        let plan = try WorktreeModule().plan(context)
        #expect(plan.actions.isEmpty)
        #expect(plan.kept.first?.reason == "Not merged into main")
    }

    @Test("Uncommitted changes make it 'needs review', never removed")
    func uncommittedChangesNeedReview() throws {
        let (context, _) = setUp(status: " M Sources/App.swift\n?? notes.txt\n")
        let plan = try WorktreeModule().plan(context)

        let action = try #require(plan.actions.first)
        #expect(action.kind == .reviewWorktree)
        #expect(action.requiresReview)
        #expect(plan.executableActions.isEmpty)
        #expect(plan.reclaimableBytes == 0)
    }

    @Test("A folder used by a process is kept")
    func inUseIsKept() throws {
        let (context, _) = setUp(usedPaths: ["/", worktree + "/Sources"])
        let plan = try WorktreeModule().plan(context)
        #expect(plan.actions.isEmpty)
        #expect(plan.kept.first?.reason == "A process is using this folder")
    }

    @Test("A recently modified worktree is kept")
    func recentIsKept() throws {
        let (context, _) = setUp(idleDays: 0.2)
        let plan = try WorktreeModule().plan(context)
        #expect(plan.actions.isEmpty)
        #expect(plan.kept.first?.reason.hasPrefix("Modified") == true)
    }

    @Test("Without project roots the module explains what to do")
    func noRoots() throws {
        let runner = FakeRunner()
        let plan = try WorktreeModule().plan(makeContext(runner: runner))
        #expect(plan.actions.isEmpty)
        #expect(plan.notes.first?.contains("No project roots") == true)
        #expect(runner.calls.isEmpty)
    }

    @Test("Porcelain parsing")
    func parsing() {
        let entries = GitParser.worktrees("""
        worktree /a
        HEAD 1
        branch refs/heads/main

        worktree /a-work/x
        HEAD 2
        detached
        locked reason

        worktree /a-work/y
        HEAD 3
        branch refs/heads/feat/y
        prunable gitdir file points to non-existent location

        """)
        #expect(entries.count == 3)
        #expect(entries[1].branch == nil && entries[1].isLocked)
        #expect(entries[2].branch == "feat/y" && entries[2].isPrunable)
        #expect(GitParser.trailingNumber("feature-107") == "107")
        #expect(GitParser.nameEndsWithNumber("XX-107", "107"))
        #expect(!GitParser.nameEndsWithNumber("XX-1107", "107"))
    }
}
