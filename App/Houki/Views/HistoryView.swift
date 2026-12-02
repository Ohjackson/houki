import HoukiCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Table(model.history) {
            TableColumn("Time") { entry in
                Text(entry.time, format: .dateTime.year().month().day().hour().minute())
            }
            .width(min: 120, ideal: 140)
            TableColumn("Module") { entry in Text(model.displayName(entry.module)) }
                .width(min: 70, ideal: 90)
            TableColumn("Item") { entry in Text(entry.item).help(entry.item) }
            TableColumn("Action") { entry in Text(entry.action) }
                .width(min: 90, ideal: 120)
            TableColumn("Freed") { entry in
                Text(entry.bytes > 0 ? ByteFormat.string(entry.bytes) : "").monospacedDigit()
            }
            .width(min: 60, ideal: 80)
            TableColumn("Result") { entry in
                HistoryResultLabel(entry: entry)
            }
            .width(min: 70, ideal: 160)
        }
        .overlay {
            if model.history.isEmpty {
                Text("Nothing cleaned yet.").foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 720, minHeight: 360)
        .onAppear { model.reloadHistory() }
    }
}

struct HistoryResultLabel: View {
    let entry: HistoryEntry

    var body: some View {
        switch entry.result {
        case .ok: Text("OK").foregroundStyle(.green)
        case .failed: Text("Failed: \(entry.message ?? "")").foregroundStyle(.red).help(entry.message ?? "")
        case .skipped: Text("Skipped: \(entry.message ?? "")").foregroundStyle(.secondary).help(entry.message ?? "")
        }
    }
}
