import Foundation

/// Keeps one iPhone, iPad and Apple Watch on the newest runtimes and removes the rest.
public struct SimulatorModule: CleanupModule {
    public let id = ModuleID.simulators
    public let displayName = "Simulators"

    public init() {}

    public func plan(_ context: HoukiContext) throws -> ModulePlan {
        try planner(context).makePlan()
    }

    public func scan(_ context: HoukiContext) throws -> ModuleScan {
        let planner = try planner(context)
        let plan = planner.makePlan()
        let snapshot = planner.snapshot
        let keeperUDIDs = Set(plan.simulators?.keepers.compactMap(\.udid) ?? [])
        let deleting = Dictionary(plan.actions.compactMap { action in action.parameters["udid"].map { ($0, action) } },
                                  uniquingKeysWith: { a, _ in a })
        var items: [ScanItem] = snapshot.devices.map { device in
            let status: String
            if keeperUDIDs.contains(device.udid) {
                status = "keeper"
            } else if let action = deleting[device.udid] {
                status = "remove: \(action.reason)"
            } else if !device.isAvailable {
                status = "unavailable"
            } else if let kept = plan.kept.first(where: { $0.title == planner.describe(device) }) {
                status = "keep: \(kept.reason)"
            } else {
                status = device.state.lowercased()
            }
            return ScanItem(name: device.name, detail: planner.describe(device).replacingOccurrences(of: device.name + " ", with: ""),
                            status: status, bytes: device.dataPathSize)
        }
        let latest = Set(snapshot.latestRuntimes.values.map(\.identifier))
        items += snapshot.runtimes.map { runtime in
            let size = snapshot.images.first { $0.runtimeIdentifier == runtime.identifier }?.sizeBytes
            return ScanItem(name: "\(runtime.displayName) runtime", detail: runtime.identifier,
                            status: latest.contains(runtime.identifier) ? "newest" : (runtime.isAvailable ? "older" : "unavailable"),
                            bytes: size)
        }
        return ModuleScan(module: id, generatedAt: context.now, items: items, notes: plan.notes)
    }

    func planner(_ context: HoukiContext) throws -> SimulatorPlanner {
        let snapshot = try context.simctl()
        let commands = try context.runningCommands()
        var lastUsed: [String: Date] = [:]
        let iso = ISO8601DateFormatter()
        for device in snapshot.devices {
            let folderDate = device.deviceDirectory.flatMap { context.fileSystem.modificationDate($0) }
            let simctlDate = device.lastUsedAt.flatMap { iso.date(from: $0) }
            if let date = [folderDate, simctlDate].compactMap({ $0 }).max() {
                lastUsed[device.udid] = date
            }
        }
        return SimulatorPlanner(
            snapshot: snapshot,
            settings: context.config.modules.simulators,
            exclusions: context.config.exclusions,
            xcodebuildRunning: commands.contains("xcodebuild"),
            now: context.now,
            lastUsed: lastUsed
        )
    }

    public func execute(_ action: PlanAction, in context: HoukiContext) throws -> ExecutionOutcome {
        let runner = context.runner
        switch action.kind {
        case .createSimulator:
            guard let name = action.parameters["name"], let type = action.parameters["deviceType"],
                  let runtime = action.parameters["runtime"] else { return .skipped("Missing parameters") }
            let udid = try runner.output(["xcrun", "simctl", "create", name, type, runtime])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            context.invalidate()
            return .ok(0, "Created \(udid)")

        case .pairSimulators:
            context.invalidate()
            let fresh = try plan(context)
            guard let watchRole = action.parameters["watchRole"], let phoneRole = action.parameters["phoneRole"],
                  let watch = fresh.simulators?.keepers.first(where: { $0.role == watchRole })?.udid,
                  let phone = fresh.simulators?.keepers.first(where: { $0.role == phoneRole })?.udid
            else { return .skipped("Keepers to pair are missing") }
            if let pairID = action.parameters["unpair"] {
                _ = try? runner.run(["xcrun", "simctl", "unpair", pairID])
            }
            _ = try runner.output(["xcrun", "simctl", "pair", watch, phone])
            return .ok(0)

        case .deleteSimulator:
            guard let udid = action.parameters["udid"] else { return .skipped("Missing UDID") }
            // Re-check right before deleting: never delete a booted simulator.
            if let device = try currentDevices(runner).first(where: { $0.udid == udid }) {
                if device.isBooted { return .skipped("Booted") }
            } else {
                return .skipped("Already gone")
            }
            _ = try runner.output(["xcrun", "simctl", "delete", udid])
            return .ok(action.bytes)

        case .deleteUnavailable:
            _ = try runner.output(["xcrun", "simctl", "delete", "unavailable"])
            return .ok(action.bytes)

        case .deleteRuntime:
            guard let image = action.parameters["image"], let runtime = action.parameters["runtime"] else {
                return .skipped("Missing parameters")
            }
            if try currentDevices(runner).contains(where: { $0.runtimeIdentifier == runtime && $0.isBooted }) {
                return .skipped("A simulator on this runtime is booted")
            }
            _ = try runner.output(["xcrun", "simctl", "runtime", "delete", image], timeout: 600)
            return .ok(action.bytes)

        default:
            return .skipped("Unsupported action \(action.kind)")
        }
    }

    private func currentDevices(_ runner: CommandRunner) throws -> [SimDevice] {
        struct DeviceList: Decodable { var devices: [String: [SimDevice]] }
        let json = try runner.output(["xcrun", "simctl", "list", "devices", "-j"])
        let list = try JSONDecoder().decode(DeviceList.self, from: Data(json.utf8))
        return list.devices.flatMap { runtime, devices in
            devices.map { var d = $0; d.runtimeIdentifier = runtime; return d }
        }
    }
}
