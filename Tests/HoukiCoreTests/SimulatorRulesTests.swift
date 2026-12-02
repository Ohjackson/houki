import Foundation
import Testing
@testable import HoukiCore

@Suite("Simulator rules")
struct SimulatorRulesTests {
    let ios272 = SimctlFixture.Runtime(platform: "iOS", version: "27.2")
    let ios273 = SimctlFixture.Runtime(platform: "iOS", version: "27.3")
    let watch272 = SimctlFixture.Runtime(platform: "watchOS", version: "27.2")

    func plan(_ fixture: SimctlFixture, config: HoukiConfig = HoukiConfig(), processes: [String] = ["/bin/zsh"],
              fs: FakeFileSystem = FakeFileSystem()) throws -> (ModulePlan, FakeRunner) {
        let runner = FakeRunner()
        fixture.register(in: runner)
        stubProcesses(runner, commands: processes)
        let context = makeContext(runner: runner, fs: fs, config: config)
        return (try SimulatorModule().plan(context), runner)
    }

    func keepers(on ios: SimctlFixture.Runtime, watch: SimctlFixture.Runtime, prefix: String = "Houki ") -> [SimctlFixture.Device] {
        [
            .init(name: prefix + "iPhone", udid: "KEEP-PHONE-\(ios.version)", type: "iPhone 18 Pro", runtime: ios, lastUsed: referenceNow),
            .init(name: prefix + "iPad", udid: "KEEP-PAD-\(ios.version)", type: "iPad Pro 13-inch (M5)", runtime: ios, lastUsed: referenceNow),
            .init(name: prefix + "Apple Watch", udid: "KEEP-WATCH-\(watch.version)", type: "Apple Watch Ultra 4 (49mm)", runtime: watch, lastUsed: referenceNow),
        ]
    }

    @Test("A booted simulator is never removed, even when it is stale")
    func bootedSimulatorIsKept() throws {
        var devices = keepers(on: ios272, watch: watch272)
        devices.append(.init(name: "Demo-12", udid: "DEMO-12", type: "iPhone 17", runtime: ios272, state: "Booted",
                             lastUsed: referenceNow - 30 * day))
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: devices,
                                    pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture)

        #expect(!plan.actions.contains { $0.parameters["udid"] == "DEMO-12" })
        #expect(plan.kept.contains { $0.title.hasPrefix("Demo-12") && $0.reason == "Booted" })
    }

    @Test("A temporary simulator is removed after staleDays shut down, not before")
    func staleTemporarySimulator() throws {
        var devices = keepers(on: ios272, watch: watch272)
        devices.append(.init(name: "Demo-12", udid: "DEMO-12", type: "iPhone 17", runtime: ios272, lastUsed: referenceNow - 2 * day))
        devices.append(.init(name: "Demo-13", udid: "DEMO-13", type: "iPhone 17", runtime: ios272, lastUsed: referenceNow - 3600))
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: devices,
                                    pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture)

        let delete = try #require(plan.actions.first { $0.parameters["udid"] == "DEMO-12" })
        #expect(delete.kind == .deleteSimulator)
        #expect(delete.bytes == 2_000_000_000)
        #expect(!plan.actions.contains { $0.parameters["udid"] == "DEMO-13" })
        #expect(!plan.actions.contains { $0.parameters["udid"]?.hasPrefix("KEEP-") == true })
    }

    @Test("The data folder's modification time counts as use")
    func folderMtimeCountsAsUse() throws {
        var devices = keepers(on: ios272, watch: watch272)
        devices.append(.init(name: "Demo-12", udid: "DEMO-12", type: "iPhone 17", runtime: ios272, lastUsed: referenceNow - 5 * day))
        let fs = FakeFileSystem()
        fs.mtimes["/Users/demo/Library/Developer/CoreSimulator/Devices/DEMO-12"] = referenceNow - 600
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: devices, pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture, fs: fs)

        #expect(!plan.actions.contains { $0.parameters["udid"] == "DEMO-12" })
    }

    @Test("A new runtime: create keepers first, then remove old keepers, then the old runtime")
    func newRuntimeReplacementOrder() throws {
        let devices = keepers(on: ios272, watch: watch272)
        let fixture = SimctlFixture(runtimes: [ios272, ios273, watch272], devices: devices,
                                    pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture)

        let kinds = plan.actions.map(\.kind)
        let create = try #require(kinds.firstIndex(of: .createSimulator))
        let pair = try #require(kinds.firstIndex(of: .pairSimulators))
        let deleteOldKeeper = try #require(plan.actions.firstIndex { $0.parameters["udid"] == "KEEP-PHONE-27.2" })
        let deleteRuntime = try #require(kinds.firstIndex(of: .deleteRuntime))
        #expect(create < pair)
        #expect(pair < deleteOldKeeper)
        #expect(deleteOldKeeper < deleteRuntime)

        // The iPhone and iPad keepers move to 27.3; the watch stays on the newest watchOS.
        let created = plan.actions.filter { $0.kind == .createSimulator }
        #expect(created.count == 2)
        #expect(created.allSatisfy { $0.parameters["runtime"] == ios273.identifier })
        #expect(!plan.actions.contains { $0.parameters["udid"] == "KEEP-WATCH-27.2" })
        #expect(plan.actions.first { $0.kind == .deleteRuntime }?.parameters["runtime"] == ios272.identifier)
        #expect(plan.headline == "iOS 27.3 installed")
    }

    @Test("Removing an old runtime waits while a simulator on it is booted")
    func oldRuntimePostponedWhileBooted() throws {
        var devices = keepers(on: ios273, watch: watch272)
        devices.append(.init(name: "Demo-7", udid: "DEMO-7", type: "iPhone 17", runtime: ios272, state: "Booted"))
        let fixture = SimctlFixture(runtimes: [ios272, ios273, watch272], devices: devices,
                                    pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.3")])
        let (plan, _) = try plan(fixture)

        #expect(!plan.actions.contains { $0.kind == .deleteRuntime })
        #expect(plan.kept.contains { $0.title == "iOS 27.2 runtime" && $0.reason.contains("Demo-7") })
    }

    @Test("Keeper device types follow the preference patterns and pick the newest model")
    func keeperDeviceTypeSelection() throws {
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: [])
        let (plan, _) = try plan(fixture)

        let created = Dictionary(uniqueKeysWithValues: plan.actions.filter { $0.kind == .createSimulator }
            .map { ($0.parameters["role"]!, $0.parameters["deviceType"]!) })
        #expect(created["iPhone"] == SimctlFixture.typeID("iPhone 18 Pro"))
        #expect(created["iPad"] == SimctlFixture.typeID("iPad Pro 13-inch (M5)"))
        #expect(created["Apple Watch"] == SimctlFixture.typeID("Apple Watch Ultra 4 (49mm)"))
        #expect(plan.actions.contains { $0.kind == .pairSimulators })
        #expect(plan.simulators?.keepers.map(\.state) == [.planned, .planned, .planned])
    }

    @Test("Excluded and designated simulators are kept")
    func exclusionsAndDesignatedKeepers() throws {
        let devices: [SimctlFixture.Device] = [
            .init(name: "My Phone", udid: "MINE", type: "iPhone 17 Pro", runtime: ios272, lastUsed: referenceNow - 9 * day),
            .init(name: "Shared-1", udid: "SHARED", type: "iPhone 17", runtime: ios272, lastUsed: referenceNow - 9 * day),
        ]
        var config = HoukiConfig()
        config.modules.simulators.designatedKeepers = ["MINE"]
        config.exclusions.simulators = ["SHARED"]
        let (plan, _) = try plan(SimctlFixture(runtimes: [ios272, watch272], devices: devices), config: config)

        #expect(!plan.actions.contains { $0.kind == .deleteSimulator })
        #expect(plan.simulators?.keepers.first { $0.role == "iPhone" }?.udid == "MINE")
        #expect(!plan.actions.contains { $0.kind == .createSimulator && $0.parameters["role"] == "iPhone" })
    }

    @Test("Unavailable simulators are removed with simctl delete unavailable")
    func unavailableSimulators() throws {
        var devices = keepers(on: ios272, watch: watch272)
        devices.append(.init(name: "Gone-1", udid: "GONE-1", type: "iPhone 17", runtime: ios272, available: false))
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: devices, pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture)

        let action = try #require(plan.actions.first { $0.kind == .deleteUnavailable })
        #expect(action.title == "1 unavailable simulator")
    }

    @Test("While xcodebuild runs, the plan is blocked")
    func xcodebuildBlocksPlan() throws {
        var devices = keepers(on: ios272, watch: watch272)
        devices.append(.init(name: "Demo-12", udid: "DEMO-12", type: "iPhone 17", runtime: ios272, lastUsed: referenceNow - 9 * day))
        let fixture = SimctlFixture(runtimes: [ios272, watch272], devices: devices, pairs: [("KEEP-WATCH-27.2", "KEEP-PHONE-27.2")])
        let (plan, _) = try plan(fixture, processes: ["/bin/zsh", "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild"])

        #expect(plan.blockedReason != nil)
    }
}
