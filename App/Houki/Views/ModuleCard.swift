import HoukiCore
import SwiftUI

struct ModuleCard: View {
    let module: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let plan = model.plans[module]
        let state = model.config.state(of: module)
        let expanded = model.expanded.contains(module)
        let busy = model.busyModules.contains(module)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: module == ModuleID.simulators ? "iphone.gen3" : "arrow.triangle.branch")
                    .foregroundStyle(.secondary)
                Text(model.displayName(module)).font(.subheadline.bold())
                if let plan {
                    Text("· \(plan.executableActions.count) items · \(ByteFormat.string(plan.reclaimableBytes))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if let state { ModeBadge(enabled: state.enabled, mode: state.mode) }
            }

            if state?.enabled == false {
                Text("Turned off in Settings.").font(.caption).foregroundStyle(.secondary)
            } else if let plan {
                if let blocked = plan.blockedReason {
                    Label(blocked, systemImage: "pause.circle").font(.caption).foregroundStyle(.orange)
                }
                if !plan.reviewActions.isEmpty {
                    Text("\(plan.reviewActions.count) need review (uncommitted changes)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                HStack {
                    Button(expanded ? "Hide" : "Preview") {
                        if expanded { model.expanded.remove(module) } else { model.expanded.insert(module) }
                    }
                    .disabled(plan.actions.isEmpty && plan.kept.isEmpty)
                    Button("Clean") {
                        Task { await model.clean(module) }
                    }
                    .disabled(state?.mode == .preview || !plan.hasWork || busy || plan.blockedReason != nil)
                    .help(state?.mode == .preview ? "Preview mode: change the mode in Settings to allow cleaning." : "")
                    if busy { ProgressView().controlSize(.small) }
                }
                .controlSize(.small)
                if state?.mode == .preview, plan.hasWork {
                    Text("Preview mode: nothing is removed. Change the mode in Settings to clean.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let result = model.lastResult[module] {
                    Text(result).font(.caption).foregroundStyle(.secondary)
                }
                if expanded { details(plan) }
                ForEach(plan.notes, id: \.self) { note in
                    Text(note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Not checked yet.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    @ViewBuilder
    private func details(_ plan: ModulePlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if plan.actions.isEmpty {
                Text("Nothing to clean.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(plan.actions) { action in
                ActionRow(action: action)
            }
            if !plan.kept.isEmpty {
                DisclosureGroup("Kept (\(plan.kept.count))") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(plan.kept, id: \.self) { item in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(.caption).lineLimit(1).truncationMode(.middle)
                                Text(item.reason).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
            }
        }
        .padding(.top, 2)
    }
}

struct ActionRow: View {
    let action: PlanAction

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.caption)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title).font(.caption).lineLimit(2).truncationMode(.middle)
                Text(action.reason).font(.caption2).foregroundStyle(.secondary)
                ForEach(action.related, id: \.self) { related in
                    Text("Related simulator: \(related)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if action.bytes > 0 {
                Text(ByteFormat.string(action.bytes)).font(.caption).monospacedDigit()
            }
        }
    }

    var symbol: String {
        if action.requiresReview { return "exclamationmark.circle" }
        return action.kind.isRemoval ? "minus.circle" : "plus.circle"
    }

    var color: Color {
        if action.requiresReview { return .orange }
        return action.kind.isRemoval ? .red : .green
    }
}

struct ModeBadge: View {
    let enabled: Bool
    let mode: CleanupMode

    var body: some View {
        Text(enabled ? mode.title : String(localized: "Off"))
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background.opacity(0.18), in: Capsule())
            .foregroundStyle(background)
    }

    var background: Color {
        guard enabled else { return .secondary }
        switch mode {
        case .preview: return .secondary
        case .confirm: return .blue
        case .auto: return .green
        }
    }
}

extension CleanupMode {
    var title: String {
        switch self {
        case .preview: String(localized: "Preview")
        case .confirm: String(localized: "Confirm")
        case .auto: String(localized: "Auto")
        }
    }

    var explanation: String {
        switch self {
        case .preview: String(localized: "Only show what would be removed.")
        case .confirm: String(localized: "Remove when you press Clean.")
        case .auto: String(localized: "Remove automatically on each check.")
        }
    }
}
