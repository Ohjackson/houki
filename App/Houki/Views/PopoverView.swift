import HoukiCore
import SwiftUI

struct PopoverView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.config.projectRoots.isEmpty { onboarding }
                    LocalAPISection(monitor: model.localAPI)
                    DiskSection(plan: model.plans[ModuleID.disk])
                    ForEach(model.cleanupModules, id: \.self) { module in
                        ModuleCard(module: module)
                    }
                    KeepersSection(keepers: model.plans[ModuleID.simulators]?.simulators?.keepers ?? [])
                    HistorySection()
                    if let error = model.lastError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                }
                .padding(12)
            }
            .frame(height: 520)
            Divider()
            footer
        }
        .frame(width: 400)
    }

    private var header: some View {
        HStack {
            Text("Houki").font(.headline)
            if let last = model.lastRefresh {
                Text("Checked \(last, style: .relative) ago")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    Task { await model.localAPI.check() }
                    Task { await model.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Check now")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choose your project folders").font(.subheadline.bold())
            Text("Houki looks for git worktrees in the folders you choose. Nothing is removed until you change a module's mode.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add Folder…") { model.addProjectRoot() }
        }
        .cardStyle()
    }

    private var footer: some View {
        HStack {
            Button("Settings…") { Windows.show(WindowID.settings) }
            Spacer()
            Button("Quit Houki") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct LocalAPISection: View {
    let monitor: LocalAPIMonitor

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "network")
                .foregroundStyle(.secondary)
            Text("Local API").font(.subheadline.bold())
            Text(verbatim: monitor.address)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            if monitor.isChecking {
                ProgressView().controlSize(.mini)
            }
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
        }
        .cardStyle()
        .help(help)
    }

    private var title: LocalizedStringKey {
        switch monitor.status {
        case .unknown: "Checking…"
        case .running: "On"
        case .stopped: "Off"
        case .otherService: "Port in use"
        }
    }

    private var color: Color {
        switch monitor.status {
        case .unknown: .secondary
        case .running: .green
        case .stopped: .secondary
        case .otherService: .orange
        }
    }

    private var help: LocalizedStringKey {
        switch monitor.status {
        case .otherService: "Another app is answering on this port. Change the port in Settings."
        default: "Whether the local browser API is answering on this port."
        }
    }
}

struct DiskSection: View {
    let plan: ModulePlan?

    var body: some View {
        if let disk = plan?.disk, let capacity = disk.capacity {
            let used = Double(capacity.total - capacity.available)
            let fraction = capacity.total > 0 ? used / Double(capacity.total) : 0
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Disk", systemImage: "internaldrive")
                        .font(.subheadline.bold())
                    Spacer()
                    Text("\(ByteFormat.string(capacity.available)) free of \(ByteFormat.string(capacity.total))")
                        .font(.caption)
                        .monospacedDigit()
                }
                ProgressView(value: fraction)
                    .tint(color(disk.level))
                if disk.level != .ok {
                    Text(disk.level == .critical ? "Disk almost full" : "Low disk space")
                        .font(.caption.bold())
                        .foregroundStyle(color(disk.level))
                }
            }
            .cardStyle()
        }
    }

    func color(_ level: DiskLevel) -> Color {
        switch level {
        case .ok: .accentColor
        case .warning: .orange
        case .critical: .red
        }
    }
}

struct KeepersSection: View {
    let keepers: [KeeperStatus]

    var body: some View {
        if !keepers.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Kept simulators", systemImage: "iphone")
                    .font(.subheadline.bold())
                ForEach(keepers) { keeper in
                    HStack(spacing: 6) {
                        Image(systemName: symbol(keeper.role))
                            .frame(width: 16)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(keeper.name).font(.caption)
                            Text([keeper.deviceType, keeper.runtime].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        stateLabel(keeper.state)
                    }
                }
            }
            .cardStyle()
        }
    }

    func symbol(_ role: String) -> String {
        switch role {
        case "iPad": "ipad"
        case "Apple Watch": "applewatch"
        default: "iphone"
        }
    }

    @ViewBuilder
    func stateLabel(_ state: KeeperStatus.State) -> some View {
        switch state {
        case .ready: Text("Ready").font(.caption2).foregroundStyle(.green)
        case .planned: Text("Will be created").font(.caption2).foregroundStyle(.orange)
        case .missingRuntime: Text("No runtime").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct HistorySection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Recent activity", systemImage: "clock")
                    .font(.subheadline.bold())
                Spacer()
                Button("Show All") { Windows.show(WindowID.history) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            if model.history.isEmpty {
                Text("Nothing cleaned yet.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.history.prefix(5)) { entry in
                HistoryRow(entry: entry, compact: true)
            }
        }
        .cardStyle()
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry
    var compact = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.caption)
            Text(entry.item)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if entry.bytes > 0 {
                Text(ByteFormat.string(entry.bytes)).monospacedDigit().foregroundStyle(.secondary)
            }
            Group {
                if compact {
                    Text(entry.time, format: .relative(presentation: .numeric))
                } else {
                    Text(entry.time, format: .dateTime)
                }
            }
            .foregroundStyle(.secondary)
        }
        .font(.caption)
        .help(entry.message ?? entry.action)
    }

    var symbol: String {
        switch entry.result {
        case .ok: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .skipped: "minus.circle"
        }
    }

    var color: Color {
        switch entry.result {
        case .ok: .green
        case .failed: .red
        case .skipped: .secondary
        }
    }
}

extension View {
    func cardStyle() -> some View {
        padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}
