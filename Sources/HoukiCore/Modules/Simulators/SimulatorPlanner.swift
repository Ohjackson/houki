import Foundation

/// Pure simulator rules: turns a `simctl` snapshot into a plan. No commands are run here.
public struct SimulatorPlanner: Sendable {
    public var snapshot: SimctlSnapshot
    public var settings: SimulatorSettings
    public var exclusions: Exclusions
    public var xcodebuildRunning: Bool
    public var now: Date
    /// When each device was last used (newest of its data-folder mtime and simctl's `lastUsedAt`).
    public var lastUsed: [String: Date]

    public init(snapshot: SimctlSnapshot, settings: SimulatorSettings, exclusions: Exclusions,
                xcodebuildRunning: Bool, now: Date, lastUsed: [String: Date]) {
        self.snapshot = snapshot
        self.settings = settings
        self.exclusions = exclusions
        self.xcodebuildRunning = xcodebuildRunning
        self.now = now
        self.lastUsed = lastUsed
    }

    static let module = ModuleID.simulators

    public func makePlan() -> ModulePlan {
        var actions: [PlanAction] = []
        var kept: [KeptItem] = []
        var notes: [String] = []
        var keepers: [KeeperStatus] = []
        var headline: String?

        let latest = snapshot.latestRuntimes
        let designated = Set(settings.designatedKeepers)
        let excluded = Set(exclusions.simulators)
        var decided = Set<String>()
        var chosen: [String: SimDevice] = [:]
        var plannedNames: [String: String] = [:]

        // 1. Keepers: one per rule on the newest runtime of its platform.
        for rule in settings.keepers {
            let name = settings.keeperPrefix + rule.role
            guard let runtime = latest[rule.platform] else {
                keepers.append(KeeperStatus(role: rule.role, name: name, udid: nil, deviceType: nil, runtime: nil, state: .missingRuntime))
                notes.append("No \(rule.platform) runtime is installed, so no \(rule.role) is kept.")
                continue
            }
            let candidates = snapshot.devices.filter {
                $0.runtimeIdentifier == runtime.identifier && $0.isAvailable
                    && snapshot.family(of: $0) == rule.productFamily && !decided.contains($0.udid)
            }
            let existing = candidates.first { designated.contains($0.udid) }
                ?? candidates.first { $0.name == name }
                ?? candidates.first { $0.name.hasPrefix(settings.keeperPrefix) }
            if let existing {
                chosen[rule.role] = existing
                decided.insert(existing.udid)
                keepers.append(KeeperStatus(role: rule.role, name: existing.name, udid: existing.udid,
                                            deviceType: snapshot.deviceType(existing.deviceTypeIdentifier)?.name,
                                            runtime: runtime.displayName, state: .ready))
            } else if let type = chooseDeviceType(for: rule, on: runtime) {
                plannedNames[rule.role] = name
                keepers.append(KeeperStatus(role: rule.role, name: name, udid: nil, deviceType: type.name,
                                            runtime: runtime.displayName, state: .planned))
                actions.append(PlanAction(
                    id: "simulators.create.\(rule.role).\(runtime.identifier)",
                    module: Self.module,
                    kind: .createSimulator,
                    title: "\(name) (\(type.name), \(runtime.displayName))",
                    reason: "Keeper \(rule.role) for \(runtime.displayName)",
                    fingerprint: "\(runtime.identifier)|\(type.identifier)",
                    parameters: ["name": name, "deviceType": type.identifier, "runtime": runtime.identifier, "role": rule.role],
                    order: 10
                ))
            } else {
                keepers.append(KeeperStatus(role: rule.role, name: name, udid: nil, deviceType: nil,
                                            runtime: runtime.displayName, state: .missingRuntime))
                notes.append("\(runtime.displayName) supports no \(rule.productFamily) device type.")
            }
        }

        // 2. Pair keepers (watch ↔ iPhone).
        for rule in settings.keepers {
            guard let phoneRole = rule.pairWith else { continue }
            let watch = chosen[rule.role]
            let phone = chosen[phoneRole]
            let watchName = watch?.name ?? plannedNames[rule.role]
            let phoneName = phone?.name ?? plannedNames[phoneRole]
            guard let watchName, let phoneName else { continue }
            if let watch, let phone,
               snapshot.pairs.contains(where: { $0.watchUDID == watch.udid && $0.phoneUDID == phone.udid }) {
                continue
            }
            var parameters = ["watchRole": rule.role, "phoneRole": phoneRole]
            if let watch, let other = snapshot.pairs.first(where: { $0.watchUDID == watch.udid }) {
                parameters["unpair"] = other.id
            }
            actions.append(PlanAction(
                id: "simulators.pair.\(rule.role).\(phoneRole)",
                module: Self.module,
                kind: .pairSimulators,
                title: "\(watchName) ↔ \(phoneName)",
                reason: "Pair the kept \(rule.role) with the kept \(phoneRole)",
                fingerprint: "\(watch?.udid ?? "new")|\(phone?.udid ?? "new")",
                parameters: parameters,
                order: 20
            ))
        }

        // 3. Every other simulator.
        let staleInterval = settings.staleDays * 86_400
        var unavailable: [SimDevice] = []
        for device in snapshot.devices where !decided.contains(device.udid) {
            let label = describe(device)
            if excluded.contains(device.udid) {
                kept.append(KeptItem(title: label, reason: "In the do-not-delete list"))
                continue
            }
            if designated.contains(device.udid) {
                kept.append(KeptItem(title: label, reason: "Designated keeper on an older runtime (remove it from designatedKeepers to let Houki replace it)"))
                continue
            }
            if !device.isAvailable {
                unavailable.append(device)
                continue
            }
            if device.isBooted {
                kept.append(KeptItem(title: label, reason: "Booted"))
                continue
            }
            let runtime = snapshot.runtime(device.runtimeIdentifier)
            let isLatest = runtime.map { latest[$0.platformName]?.identifier == $0.identifier } ?? false
            if isFormerKeeper(device, runtime: runtime) {
                let reason = isLatest
                    ? "Duplicate keeper"
                    : "Old keeper, replaced on \(runtime.flatMap { latest[$0.platformName]?.displayName } ?? "the newest runtime")"
                actions.append(deleteAction(device, label: label, reason: reason, order: 30))
                continue
            }
            guard let last = lastUsed[device.udid] else {
                kept.append(KeptItem(title: label, reason: "Last use unknown"))
                continue
            }
            let idle = now.timeIntervalSince(last)
            if idle >= staleInterval {
                actions.append(deleteAction(device, label: label,
                                            reason: "Temporary simulator, unused for \(DurationFormat.string(idle))", order: 40))
            } else {
                kept.append(KeptItem(title: label,
                                     reason: "Temporary simulator, used \(DurationFormat.string(idle)) ago (removed after \(DurationFormat.string(staleInterval)) unused)"))
            }
        }

        // 4. Unavailable simulators (their runtime is gone).
        if !unavailable.isEmpty {
            let removable = unavailable.filter { !$0.isBooted }
            if !settings.deleteUnavailable {
                kept.append(contentsOf: unavailable.map { KeptItem(title: describe($0), reason: "Unavailable (deleteUnavailable is off)") })
            } else if snapshot.devices.contains(where: { !$0.isAvailable && excluded.contains($0.udid) }) || removable.count != unavailable.count {
                // `simctl delete unavailable` would also remove protected devices; delete one by one instead.
                for device in removable {
                    actions.append(deleteAction(device, label: describe(device), reason: "Unavailable (runtime missing)", order: 50))
                }
            } else {
                let bytes = unavailable.reduce(Int64(0)) { $0 + ($1.dataPathSize ?? 0) }
                actions.append(PlanAction(
                    id: "simulators.unavailable",
                    module: Self.module,
                    kind: .deleteUnavailable,
                    title: unavailable.count == 1 ? "1 unavailable simulator" : "\(unavailable.count) unavailable simulators",
                    reason: "Runtime missing: " + unavailable.map(\.name).joined(separator: ", "),
                    bytes: bytes,
                    fingerprint: unavailable.map(\.udid).sorted().joined(separator: ","),
                    order: 50
                ))
            }
        }

        // 5. Old runtimes: removed once no simulator on them still needs them.
        if settings.deleteOldRuntimes {
            let deleting = Set(actions.filter { $0.kind == .deleteSimulator }.compactMap { $0.parameters["udid"] })
            for runtime in snapshot.runtimes where runtime.isAvailable {
                guard let newest = latest[runtime.platformName], newest.identifier != runtime.identifier else { continue }
                let label = "\(runtime.displayName) runtime"
                if exclusions.runtimes.contains(runtime.identifier) || exclusions.runtimes.contains(runtime.displayName) {
                    kept.append(KeptItem(title: label, reason: "In the do-not-delete list"))
                    continue
                }
                let onRuntime = snapshot.devices.filter { $0.runtimeIdentifier == runtime.identifier }
                let blockers = onRuntime.filter { !deleting.contains($0.udid) }
                if !blockers.isEmpty {
                    let booted = blockers.filter(\.isBooted).map(\.name)
                    let reason = booted.isEmpty
                        ? "Waiting for simulators still on it: " + blockers.map(\.name).joined(separator: ", ")
                        : "Postponed: booted simulators on it (" + booted.joined(separator: ", ") + ")"
                    kept.append(KeptItem(title: label, reason: reason))
                    continue
                }
                guard let image = snapshot.images.first(where: { $0.runtimeIdentifier == runtime.identifier }),
                      image.deletable != false
                else {
                    kept.append(KeptItem(title: label, reason: "Bundled with Xcode; cannot be removed with simctl"))
                    continue
                }
                headline = "\(newest.displayName) installed"
                actions.append(PlanAction(
                    id: "simulators.runtime.\(runtime.identifier)",
                    module: Self.module,
                    kind: .deleteRuntime,
                    title: label,
                    reason: "Older than \(newest.displayName)",
                    bytes: image.sizeBytes ?? 0,
                    fingerprint: "\(image.identifier)|" + onRuntime.map(\.udid).sorted().joined(separator: ","),
                    parameters: ["image": image.identifier, "runtime": runtime.identifier],
                    order: 60
                ))
            }
        }
        if headline == nil, actions.contains(where: { $0.kind == .createSimulator }),
           actions.contains(where: { $0.kind == .deleteSimulator && $0.order == 30 }),
           let created = actions.first(where: { $0.kind == .createSimulator }),
           let runtimeID = created.parameters["runtime"], let runtime = snapshot.runtime(runtimeID) {
            headline = "\(runtime.displayName) installed"
        }

        return ModulePlan(
            module: Self.module,
            generatedAt: now,
            actions: actions,
            kept: kept,
            notes: notes,
            blockedReason: xcodebuildRunning ? "xcodebuild is running; simulator cleanup is skipped for this run" : nil,
            headline: headline,
            simulators: SimulatorReport(keepers: keepers)
        )
    }

    /// The newest device type for a keeper rule, following the rule's name patterns.
    public func chooseDeviceType(for rule: KeeperRule, on runtime: SimRuntime) -> SimDeviceType? {
        let supported: [SimDeviceType]
        if let list = runtime.supportedDeviceTypes {
            supported = list.compactMap { entry in
                let full = snapshot.deviceType(entry.identifier)
                    ?? SimDeviceType(identifier: entry.identifier, name: entry.name, productFamily: entry.productFamily, minRuntimeVersion: nil)
                return (entry.productFamily ?? full.productFamily) == rule.productFamily ? full : nil
            }
        } else {
            supported = snapshot.deviceTypes.filter { $0.productFamily == rule.productFamily }
        }
        guard !supported.isEmpty else { return nil }

        func newest(_ types: [SimDeviceType]) -> SimDeviceType? {
            // Higher minimum runtime = newer model. simctl lists newer models first, so ties keep list order.
            types.enumerated().max { a, b in
                let av = a.element.minRuntimeVersion ?? 0
                let bv = b.element.minRuntimeVersion ?? 0
                return av != bv ? av < bv : a.offset > b.offset
            }?.element
        }

        for pattern in rule.preferredDeviceTypes {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let matches = supported.filter {
                regex.firstMatch(in: $0.name, range: NSRange($0.name.startIndex..., in: $0.name)) != nil
            }
            if let best = newest(matches) { return best }
        }
        return newest(supported)
    }

    func isFormerKeeper(_ device: SimDevice, runtime: SimRuntime?) -> Bool {
        guard device.name.hasPrefix(settings.keeperPrefix), let runtime else { return false }
        let family = snapshot.family(of: device)
        return settings.keepers.contains { $0.platform == runtime.platformName && $0.productFamily == family }
    }

    func describe(_ device: SimDevice) -> String {
        let type = snapshot.deviceType(device.deviceTypeIdentifier)?.name
        let runtime = snapshot.runtime(device.runtimeIdentifier)?.displayName
        let detail = [type, runtime].compactMap { $0 }.joined(separator: ", ")
        return detail.isEmpty ? device.name : "\(device.name) (\(detail))"
    }

    func deleteAction(_ device: SimDevice, label: String, reason: String, order: Int) -> PlanAction {
        let lastUse = lastUsed[device.udid].map { String(Int($0.timeIntervalSince1970)) } ?? "?"
        return PlanAction(
            id: "simulators.delete.\(device.udid)",
            module: Self.module,
            kind: .deleteSimulator,
            title: label,
            reason: reason,
            bytes: device.dataPathSize ?? 0,
            fingerprint: "\(device.state)|\(device.isAvailable)|\(device.runtimeIdentifier)|\(lastUse)",
            parameters: ["udid": device.udid, "name": device.name],
            order: order
        )
    }
}
