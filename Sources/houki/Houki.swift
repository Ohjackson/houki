import ArgumentParser
import Foundation
import HoukiCore

@main
struct HoukiCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "houki",
        abstract: "Find and clean up developer leftovers on your Mac: simulators, git worktrees, disk space.",
        discussion: "Shares its config and history with the Houki menu bar app (~/Library/Application Support/Houki).",
        version: HoukiVersion.current,
        subcommands: [Scan.self, Plan.self, Apply.self, Log.self, Config.self]
    )
}

enum HoukiVersion {
    static let current = "0.1.0"
}

struct ModuleOptions: ParsableArguments {
    @Option(name: .long, help: "Only this module (simulators, worktrees, disk).")
    var module: String?

    @Option(name: .long, help: "Search this project root too, for this run only. Repeatable.")
    var root: [String] = []
}

// MARK: - scan

struct Scan: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what each module detects.")

    @OptionGroup var options: ModuleOptions

    @Flag(name: .long, help: "Measure folder sizes now (can take a few minutes on a large home folder).")
    var sizes = false

    @Flag(name: .long, help: "Print JSON.")
    var json = false

    func run() throws {
        let houki = Houki()
        let scans = try houki.scan(module: options.module,
                                   options: RunOptions(extraRoots: options.root, forceSizeSnapshot: sizes))
        if json { return try printJSON(scans) }
        for scan in scans {
            print(Style.bold(title(scan.module)))
            if scan.items.isEmpty { print("  (nothing found)") }
            for item in scan.items {
                let size = item.bytes.map { ByteFormat.string($0) } ?? ""
                print("  " + pad(item.name, 34) + " " + pad(item.detail, 30) + " " + pad(size, 10) + " " + Style.dim(item.status))
            }
            for note in scan.notes { print("  " + Style.dim("note: " + note)) }
            print()
        }
    }
}

// MARK: - plan

struct Plan: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what would be removed, why, and how much space it frees. Changes nothing.")

    @OptionGroup var options: ModuleOptions

    @Flag(name: .long, help: "Print JSON.")
    var json = false

    @Flag(name: .long, help: "Also list the items each module decided to keep.")
    var verbose = false

    func run() throws {
        let houki = Houki()
        let config = try houki.configStore.load()
        let plans = try houki.plan(module: options.module, options: RunOptions(extraRoots: options.root))
        if json { return try printJSON(plans) }
        for plan in plans {
            printPlan(plan, mode: config.state(of: plan.module)?.mode, verbose: verbose)
        }
        let total = plans.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        print(Style.bold("Total reclaimable: \(ByteFormat.string(total))") + Style.dim("  (nothing was changed)"))
    }
}

// MARK: - apply

struct Apply: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show the plan, ask for confirmation, then clean up.")

    @OptionGroup var options: ModuleOptions

    @Flag(name: .shortAndLong, help: "Do not ask for confirmation.")
    var yes = false

    func run() throws {
        let houki = Houki()
        let config = try houki.configStore.load()
        let runOptions = RunOptions(extraRoots: options.root)
        let plans = try houki.plan(module: options.module, options: runOptions)
        var anything = false
        for plan in plans where plan.hasWork {
            let mode = config.state(of: plan.module)?.mode
            printPlan(plan, mode: mode, verbose: false)
            if mode == .preview {
                print(Style.yellow("  Skipped: \(plan.module) is in preview mode. Run `houki config mode \(plan.module) confirm` to allow cleaning."))
                print()
                continue
            }
            anything = true
            if !yes {
                print("Clean \(plan.executableActions.count) item(s) from \(title(plan.module)), freeing \(ByteFormat.string(plan.reclaimableBytes))? [y/N] ", terminator: "")
                guard let answer = readLine(), ["y", "yes"].contains(answer.lowercased()) else {
                    print("  Skipped.\n")
                    continue
                }
            }
            let report = try houki.apply(plan, trigger: .user, options: runOptions)
            for entry in report.entries {
                let mark = entry.result == .ok ? Style.green("✓") : (entry.result == .failed ? Style.red("✗") : Style.yellow("–"))
                print("  \(mark) \(entry.action) \(entry.item)" + (entry.message.map { Style.dim("  " + $0) } ?? ""))
            }
            print(Style.bold("  Freed \(ByteFormat.string(report.freedBytes))") + "\n")
        }
        if !anything { print("Nothing to clean.") }
    }
}

// MARK: - log

struct Log: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what Houki did, newest first.")

    @Option(name: .shortAndLong, help: "Number of entries.")
    var limit = 20

    @Flag(name: .long, help: "Print JSON.")
    var json = false

    func run() throws {
        let entries = Houki().history.read(limit: limit)
        if json { return try printJSON(entries) }
        if entries.isEmpty { print("No history yet."); return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        for entry in entries {
            let size = entry.bytes > 0 ? ByteFormat.string(entry.bytes) : ""
            print(formatter.string(from: entry.time) + "  " + pad(entry.module, 10) + " " + pad(entry.result.rawValue, 7) + " "
                  + pad(entry.action, 18) + " " + pad(size, 9) + " " + entry.item
                  + (entry.message.map { Style.dim("  " + $0) } ?? ""))
        }
    }
}

// MARK: - config

struct Config: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or change the config.",
        subcommands: [Show.self, Mode.self, AddRoot.self, RemoveRoot.self]
    )

    struct Show: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Print the config file and its path.")
        func run() throws {
            let houki = Houki()
            let config = try houki.configStore.load()
            print(Style.dim(houki.paths.config.path))
            try printJSON(config)
        }
    }

    struct Mode: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Set a module's mode: preview, confirm or auto.")
        @Argument(help: "Module id.") var module: String
        @Argument(help: "preview, confirm or auto.") var mode: String
        func run() throws {
            guard let value = CleanupMode(rawValue: mode) else { throw ValidationError("Mode must be preview, confirm or auto.") }
            _ = try Houki().configStore.update { try $0.setMode(value, for: module) }
            print("\(module): \(value.rawValue)")
        }
    }

    struct AddRoot: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "add-root", abstract: "Add a project root folder.")
        @Argument(help: "Folder path.") var path: String
        func run() throws {
            let full = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
            let config = try Houki().configStore.update { config in
                if !config.projectRoots.contains(full) { config.projectRoots.append(full) }
            }
            config.projectRoots.forEach { print($0) }
        }
    }

    struct RemoveRoot: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "remove-root", abstract: "Remove a project root folder.")
        @Argument(help: "Folder path.") var path: String
        func run() throws {
            let full = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
            let config = try Houki().configStore.update { $0.projectRoots.removeAll { $0 == full || $0 == path } }
            config.projectRoots.forEach { print($0) }
        }
    }
}

// MARK: - Output

func printPlan(_ plan: ModulePlan, mode: CleanupMode?, verbose: Bool) {
    let header = plan.disk != nil
        ? title(plan.module)
        : "\(title(plan.module)) · \(plan.executableActions.count) item(s) · \(ByteFormat.string(plan.reclaimableBytes))"
    print(Style.bold(header) + Style.dim("   mode: \(mode?.rawValue ?? "-")"))
    if let headline = plan.headline { print("  " + headline) }
    if let blocked = plan.blockedReason { print("  " + Style.yellow("Blocked: " + blocked)) }

    if let disk = plan.disk {
        if let capacity = disk.capacity {
            let used = capacity.total - capacity.available
            let percent = capacity.total > 0 ? Int(Double(used) / Double(capacity.total) * 100) : 0
            let level = disk.level == .ok ? Style.green("ok") : (disk.level == .warning ? Style.yellow("warning") : Style.red("critical"))
            print("  Free \(ByteFormat.string(capacity.available)) of \(ByteFormat.string(capacity.total)) (\(percent)% used) · \(level)")
        }
        if !disk.topGrowth.isEmpty {
            print("  Grew most in the last 24 h:")
            for growth in disk.topGrowth {
                print("    +" + pad(ByteFormat.string(growth.growth), 10) + " " + abbreviate(growth.path))
            }
        }
    }

    if let keepers = plan.simulators?.keepers, !keepers.isEmpty {
        print("  Keepers")
        for keeper in keepers {
            let state: String
            switch keeper.state {
            case .ready: state = Style.green("ready")
            case .planned: state = Style.yellow("will be created")
            case .missingRuntime: state = Style.red("no runtime")
            }
            let detail = [keeper.deviceType, keeper.runtime].compactMap { $0 }.joined(separator: " · ")
            print("    " + pad(keeper.role, 12) + " " + pad(keeper.name, 22) + " " + pad(detail, 34) + " " + state)
        }
    }

    if !plan.actions.isEmpty {
        print("  Plan")
        for action in plan.actions {
            let symbol = action.requiresReview ? Style.yellow("?") : (action.kind.isRemoval ? Style.red("−") : Style.green("+"))
            let size = action.bytes > 0 ? ByteFormat.string(action.bytes) : ""
            print("    \(symbol) " + pad(action.title, 52) + " " + pad(size, 9) + " " + Style.dim(action.reason))
            for related in action.related {
                print("        " + Style.dim("related simulator: " + related))
            }
        }
    }
    if verbose && !plan.kept.isEmpty {
        print("  Kept")
        for item in plan.kept {
            print("    · " + pad(item.title, 52) + " " + Style.dim(item.reason))
        }
    } else if !plan.kept.isEmpty {
        print("  " + Style.dim("\(plan.kept.count) item(s) kept (use --verbose to list)"))
    }
    for note in plan.notes { print("  " + Style.dim("note: " + note)) }
    print()
}

func title(_ module: String) -> String {
    (try? Houki().module(module).displayName) ?? module
}

func abbreviate(_ path: String) -> String {
    LocalFileSystem().abbreviate(path)
}

func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}

enum Style {
    static let enabled = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    static func wrap(_ code: String, _ text: String) -> String { enabled ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text }
    static func bold(_ t: String) -> String { wrap("1", t) }
    static func dim(_ t: String) -> String { wrap("2", t) }
    static func red(_ t: String) -> String { wrap("31", t) }
    static func green(_ t: String) -> String { wrap("32", t) }
    static func yellow(_ t: String) -> String { wrap("33", t) }
}
