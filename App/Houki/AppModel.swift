import AppKit
import Foundation
import HoukiCore
import Observation
import ServiceManagement
import SwiftUI

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let houki = Houki()
    private(set) var config = HoukiConfig()
    private(set) var plans: [String: ModulePlan] = [:]
    private(set) var history: [HistoryEntry] = []
    private(set) var isRefreshing = false
    private(set) var lastRefresh: Date?
    private(set) var busyModules: Set<String> = []
    private(set) var lastResult: [String: String] = [:]
    private(set) var simulatorChoices: [SimDevice] = []
    var lastError: String?
    var expanded: Set<String> = []

    @ObservationIgnored private var hourlyTimer: Timer?
    @ObservationIgnored private var runtimeTimer: Timer?
    @ObservationIgnored private var knownRuntimes: Set<String>?
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var sizeSnapshotRunning = false
    @ObservationIgnored let notifier = Notifier()

    private init() {
        reloadConfig()
        reloadHistory()
        notifier.onClean = { module in
            Task { @MainActor in await AppModel.shared.clean(module) }
        }
        notifier.setUp()
        start()
    }

    // MARK: Schedule

    /// Scan at launch, then every hour, and right away when the installed runtimes change.
    private func start() {
        Task { await refresh() }
        hourlyTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in await AppModel.shared.refresh() }
        }
        runtimeTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            Task { @MainActor in await AppModel.shared.checkRuntimes() }
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        reloadConfig()
        let houki = self.houki
        do {
            let result = try await Task.detached(priority: .utility) { try houki.plan() }.value
            plans = Dictionary(result.map { ($0.module, $0) }, uniquingKeysWith: { a, _ in a })
            lastError = nil
        } catch {
            lastError = "\(error)"
        }
        lastRefresh = Date()
        await runAutomaticCleanups()
        notifyAboutPlans()
        reloadHistory()
        takeSizeSnapshotIfDue()
        if knownRuntimes == nil { await checkRuntimes() }
    }

    func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    private func refreshModule(_ module: String) async {
        let houki = self.houki
        let task = Task.detached(priority: .utility) { try houki.plan(module: module).first }
        if let plan = try? await task.value {
            plans[module] = plan
        }
    }

    private func checkRuntimes() async {
        let runner = houki.runner
        let ids: Set<String>? = await Task.detached(priority: .utility) {
            struct List: Decodable {
                struct Runtime: Decodable { var identifier: String }
                var runtimes: [Runtime]
            }
            guard let json = try? runner.output(["xcrun", "simctl", "list", "runtimes", "-j"]),
                  let list = try? JSONDecoder().decode(List.self, from: Data(json.utf8)) else { return nil }
            return Set(list.runtimes.map(\.identifier))
        }.value
        guard let ids else { return }
        defer { knownRuntimes = ids }
        if let known = knownRuntimes, known != ids {
            await refresh()
        }
    }

    private func takeSizeSnapshotIfDue() {
        guard !sizeSnapshotRunning, config.modules.disk.enabled else { return }
        sizeSnapshotRunning = true
        let houki = self.houki
        Task {
            let plan = try? await Task.detached(priority: .background) {
                try houki.plan(module: ModuleID.disk, options: RunOptions(allowSizeSnapshot: true)).first
            }.value
            if let plan { plans[ModuleID.disk] = plan }
            sizeSnapshotRunning = false
        }
    }

    // MARK: Clean

    func clean(_ module: String, trigger: Houki.Trigger = .user) async {
        if plans[module] == nil { await refresh() }
        guard let plan = plans[module], !busyModules.contains(module) else { return }
        busyModules.insert(module)
        defer { busyModules.remove(module) }
        let houki = self.houki
        do {
            let report = try await Task.detached(priority: .userInitiated) { try houki.apply(plan, trigger: trigger) }.value
            let message = Self.resultMessage(report)
            lastResult[module] = message
            if trigger == .automatic, !report.entries.isEmpty {
                notifier.notify(title: displayName(module), body: message, module: module, canClean: false)
            }
        } catch {
            lastResult[module] = "\(error)"
        }
        await refreshModule(module)
        reloadHistory()
    }

    private func runAutomaticCleanups() async {
        for module in cleanupModules where config.state(of: module)?.mode == .auto && plans[module]?.hasWork == true {
            await clean(module, trigger: .automatic)
        }
    }

    // MARK: Notifications

    private func notifyAboutPlans() {
        let defaults = UserDefaults.standard
        for module in cleanupModules {
            let key = "notifiedPlan.\(module)"
            guard let plan = plans[module], plan.hasWork, let mode = config.state(of: module)?.mode, mode != .auto else {
                defaults.removeObject(forKey: key)
                continue
            }
            guard defaults.string(forKey: key) != plan.signature else { continue }
            defaults.set(plan.signature, forKey: key)
            notifier.notify(title: displayName(module), body: Self.planMessage(plan), module: module, canClean: mode == .confirm)
        }

        if let disk = plans[ModuleID.disk]?.disk {
            let key = "notifiedDiskLevel"
            let previous = defaults.object(forKey: key) as? Int
            if DiskRules.shouldNotify(previous: previous.flatMap(DiskLevel.init(rawValue:)), current: disk.level),
               let capacity = disk.capacity {
                let free = ByteFormat.string(capacity.available)
                let body = disk.level == .critical
                    ? String(localized: "Disk almost full: \(free) free")
                    : String(localized: "Low disk space: \(free) free")
                notifier.notify(title: "Houki", body: body, module: ModuleID.disk, canClean: false)
            }
            defaults.set(disk.level.rawValue, forKey: key)
        }
    }

    static func planMessage(_ plan: ModulePlan) -> String {
        var parts: [String] = []
        let actions = plan.executableActions
        let simulators = actions.filter { $0.kind == .deleteSimulator }.count
        if simulators > 0 { parts.append(String(localized: "\(simulators) old simulators")) }
        let unavailable = actions.contains { $0.kind == .deleteUnavailable }
        if unavailable { parts.append(String(localized: "unavailable simulators")) }
        let runtimeBytes = actions.filter { $0.kind == .deleteRuntime }.reduce(Int64(0)) { $0 + $1.bytes }
        if runtimeBytes > 0 { parts.append(String(localized: "\(ByteFormat.string(runtimeBytes)) runtime")) }
        let worktrees = actions.filter { $0.kind == .removeWorktree }
        if !worktrees.isEmpty {
            let size = ByteFormat.string(worktrees.reduce(0) { $0 + $1.bytes })
            parts.append(String(localized: "\(worktrees.count) merged worktrees (\(size))"))
        }
        if parts.isEmpty {
            parts.append(String(localized: "\(actions.count) items"))
        }
        let list = ListFormatter.localizedString(byJoining: parts)
        if let headline = plan.headline {
            return String(localized: "\(headline) → clean \(list)")
        }
        return String(localized: "Ready to clean \(list)")
    }

    static func resultMessage(_ report: ApplyReport) -> String {
        if report.entries.count == 1, report.entries[0].result == .skipped, let message = report.entries[0].message {
            return String(localized: "Skipped: \(message)")
        }
        var message = String(localized: "Cleaned \(report.succeeded) items, freed \(ByteFormat.string(report.freedBytes))")
        if report.skipped > 0 { message += " · " + String(localized: "\(report.skipped) skipped") }
        if report.failed > 0 { message += " · " + String(localized: "\(report.failed) failed") }
        return message
    }

    // MARK: Config

    func reloadConfig() {
        do {
            config = try houki.configStore.load()
        } catch {
            lastError = "\(error)"
        }
    }

    func reloadHistory() {
        history = houki.history.read(limit: 500)
    }

    func updateConfig(_ change: (inout HoukiConfig) -> Void) {
        do {
            config = try houki.configStore.update { change(&$0) }
            scheduleRefresh()
        } catch {
            lastError = "\(error)"
        }
    }

    func binding<T>(_ keyPath: WritableKeyPath<HoukiConfig, T>) -> Binding<T> {
        Binding(get: { self.config[keyPath: keyPath] },
                set: { value in self.updateConfig { $0[keyPath: keyPath] = value } })
    }

    func addProjectRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose folders that contain your git repositories.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        let paths = panel.urls.map(\.path)
        updateConfig { config in
            for path in paths where !config.projectRoots.contains(path) { config.projectRoots.append(path) }
        }
    }

    func chooseExcludedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        updateConfig { config in
            if !config.exclusions.paths.contains(path) { config.exclusions.paths.append(path) }
        }
    }

    func loadSimulatorChoices() async {
        let runner = houki.runner
        let devices = await Task.detached(priority: .utility) {
            (try? SimctlSnapshot.load(runner: runner))?.devices ?? []
        }.value
        simulatorChoices = devices.sorted { $0.name < $1.name }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: Display

    /// Modules that can remove things (every module except disk).
    var cleanupModules: [String] {
        houki.modules.map(\.id).filter { $0 != ModuleID.disk }
    }

    func displayName(_ module: String) -> String {
        switch module {
        case ModuleID.simulators: String(localized: "Simulators")
        case ModuleID.worktrees: String(localized: "Worktrees")
        case ModuleID.disk: String(localized: "Disk")
        default: (try? houki.module(module).displayName) ?? module
        }
    }

    var iconState: IconState {
        if plans[ModuleID.disk]?.disk?.level == .critical { return .critical }
        if cleanupModules.contains(where: { plans[$0]?.hasWork == true }) { return .hasWork }
        return .idle
    }
}
