import Foundation
import Testing
@testable import HoukiCore

@Suite("Engine, config and history")
struct EngineTests {
    let ios = SimctlFixture.Runtime(platform: "iOS", version: "27.2")
    let watch = SimctlFixture.Runtime(platform: "watchOS", version: "27.2")

    func engine(mode: CleanupMode?, processes: [String] = ["/bin/zsh"], staleDevice: Bool = true) throws -> (Houki, FakeRunner) {
        let runner = FakeRunner()
        var devices: [SimctlFixture.Device] = [
            .init(name: "Houki iPhone", udid: "P", type: "iPhone 18 Pro", runtime: ios, lastUsed: referenceNow),
            .init(name: "Houki iPad", udid: "T", type: "iPad Pro 13-inch (M5)", runtime: ios, lastUsed: referenceNow),
            .init(name: "Houki Apple Watch", udid: "W", type: "Apple Watch Ultra 4 (49mm)", runtime: watch, lastUsed: referenceNow),
        ]
        if staleDevice {
            devices.append(.init(name: "Demo-12", udid: "DEMO-12", type: "iPhone 17", runtime: ios, lastUsed: referenceNow - 5 * day))
        }
        SimctlFixture(runtimes: [ios, watch], devices: devices, pairs: [("W", "P")]).register(in: runner)
        stubProcesses(runner, commands: processes)
        runner.on("xcrun simctl delete DEMO-12", stdout: "")

        let paths = HoukiPaths(directory: temporaryDirectory())
        let houki = Houki(paths: paths, runner: runner, fileSystem: FakeFileSystem(), modules: [SimulatorModule()],
                          clock: { referenceNow })
        if let mode {
            _ = try houki.configStore.update { try $0.setMode(mode, for: ModuleID.simulators) }
        }
        return (houki, runner)
    }

    @Test("A fresh config has every module in preview mode")
    func defaultsArePreview() throws {
        let store = ConfigStore(paths: HoukiPaths(directory: temporaryDirectory()))
        let config = try store.load()
        for id in [ModuleID.simulators, ModuleID.worktrees, ModuleID.disk] {
            #expect(config.state(of: id) == ModuleState(enabled: true, mode: .preview))
        }
        #expect(config.projectRoots.isEmpty)
        #expect(FileManager.default.fileExists(atPath: store.paths.config.path))
    }

    @Test("A partial config file fills in defaults")
    func partialConfig() throws {
        let data = Data(#"{"projectRoots":["~/code"],"modules":{"worktrees":{"mode":"confirm"}}}"#.utf8)
        let config = try JSONDecoder().decode(HoukiConfig.self, from: data)
        #expect(config.projectRoots == ["~/code"])
        #expect(config.modules.worktrees.mode == .confirm)
        #expect(config.modules.worktrees.idleDays == 1)
        #expect(config.modules.simulators.mode == .preview)
        #expect(config.modules.simulators.keepers.count == 3)
    }

    @Test("Planning simulators checks running commands with ps but does not run lsof")
    func simulatorPlanSkipsLsof() throws {
        let (houki, runner) = try engine(mode: nil)
        _ = try houki.plan()
        #expect(runner.commandLines.contains { $0.hasPrefix("ps ") })
        #expect(!runner.commandLines.contains { $0.hasPrefix("lsof") })
    }

    @Test("Preview mode refuses to apply and runs nothing")
    func previewRefusesApply() throws {
        let (houki, runner) = try engine(mode: nil)
        let plan = try #require(try houki.plan().first)
        #expect(throws: HoukiError.previewMode(ModuleID.simulators)) { try houki.apply(plan, trigger: .user) }
        #expect(runner.destructiveCalls.isEmpty)
    }

    @Test("Confirm mode deletes on user request, logs it, and refuses automatic runs")
    func confirmApply() throws {
        let (houki, runner) = try engine(mode: .confirm)
        let plan = try #require(try houki.plan().first)
        #expect(throws: HoukiError.notAutomatic(ModuleID.simulators)) { try houki.apply(plan, trigger: .automatic) }

        let report = try houki.apply(plan, trigger: .user)
        #expect(runner.destructiveCalls == ["xcrun simctl delete DEMO-12"])
        #expect(report.freedBytes == 2_000_000_000)
        let history = houki.history.read()
        #expect(history.count == 1)
        #expect(history.first?.item.hasPrefix("Demo-12") == true)
        #expect(history.first?.result == .ok)
    }

    @Test("Items that changed after the plan was made are skipped")
    func changedItemsAreSkipped() throws {
        let (houki, runner) = try engine(mode: .auto)
        var plan = try #require(try houki.plan().first)
        // Pretend the approved plan saw an older state of Demo-12.
        plan.actions = plan.actions.map { var a = $0; a.fingerprint = "stale"; return a }
        let report = try houki.apply(plan, trigger: .automatic)
        #expect(runner.destructiveCalls.isEmpty)
        #expect(report.skipped == 1)
        #expect(houki.history.read().first?.result == .skipped)
    }

    @Test("While xcodebuild runs, apply skips the run and records why")
    func xcodebuildSkipsRun() throws {
        let (houki, runner) = try engine(mode: .auto, processes: ["/usr/bin/xcodebuild"])
        let plan = try #require(try houki.plan().first)
        let report = try houki.apply(plan, trigger: .automatic)
        #expect(runner.destructiveCalls.isEmpty)
        #expect(report.entries.first?.result == .skipped)
        #expect(report.entries.first?.message?.contains("xcodebuild") == true)
    }

    @Test("History is read newest first")
    func historyOrder() throws {
        let store = HistoryStore(url: temporaryDirectory().appendingPathComponent("history.jsonl"))
        try store.append([HistoryEntry(time: referenceNow, module: "m", item: "a", action: "x", bytes: 1, result: .ok)])
        try store.append([HistoryEntry(time: referenceNow + 1, module: "m", item: "b", action: "x", bytes: 2, result: .failed)])
        #expect(store.read().map(\.item) == ["b", "a"])
        #expect(store.read(limit: 1).map(\.item) == ["b"])
    }
}
