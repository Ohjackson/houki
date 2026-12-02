import HoukiCore
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            ModuleSettingsView().tabItem { Label("Modules", systemImage: "square.stack.3d.up") }
            ExclusionSettings().tabItem { Label("Do Not Delete", systemImage: "lock.shield") }
        }
        .frame(width: 560, height: 520)
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = false
    @State private var language = AppLanguage.current
    @State private var languageChanged = false

    var body: some View {
        Form {
            Section {
                Label("Houki runs in the menu bar. If you can't see the broom icon, the menu bar may be full; open Houki again to bring back this window.", systemImage: "menubar.rectangle")
                    .foregroundStyle(.secondary)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, value in
                        if model.launchAtLogin != value { model.launchAtLogin = value }
                    }
            }
            Section {
                Picker("Language", selection: $language) {
                    ForEach(AppLanguage.allCases) { option in
                        if let name = option.nativeName {
                            Text(verbatim: name).tag(option)
                        } else {
                            Text("System").tag(option)
                        }
                    }
                }
                .onChange(of: language) { _, value in
                    AppLanguage.apply(value)
                    languageChanged = true
                }
                if languageChanged {
                    HStack {
                        Text("Restart Houki to use the new language.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart Now") { AppLanguage.relaunch() }
                    }
                }
            }
            Section {
                if model.config.projectRoots.isEmpty {
                    Text("No folders yet. Worktrees are found in git repositories inside these folders (up to two levels deep).")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.config.projectRoots, id: \.self) { root in
                    HStack {
                        Image(systemName: "folder")
                        Text(root).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(role: .destructive) {
                            model.updateConfig { $0.projectRoots.removeAll { $0 == root } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
                Button("Add Folder…") { model.addProjectRoot() }
            } header: {
                Text("Project folders")
            }
            Section {
                TextField("Port", value: Binding(get: { model.localAPI.port },
                                                 set: { model.localAPI.setPort($0) }),
                          format: .number.grouping(.never))
                Text("Houki shows in the menu bar whether the local browser API is answering at 127.0.0.1 on this port.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Local API")
            }
            Section {
                LabeledContent("Config file") {
                    Text(model.houki.paths.config.path).textSelection(.enabled).font(.caption)
                }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.houki.paths.config])
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = model.launchAtLogin }
    }
}

struct ModuleSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Simulators") {
                Toggle("Enabled", isOn: model.binding(\.modules.simulators.enabled))
                ModePicker(mode: model.binding(\.modules.simulators.mode))
                Stepper(value: model.binding(\.modules.simulators.staleDays), in: 0...60, step: 1) {
                    Text("Remove temporary simulators after \(Int(model.config.modules.simulators.staleDays)) days unused")
                }
                Toggle("Remove older runtimes", isOn: model.binding(\.modules.simulators.deleteOldRuntimes))
                Toggle("Remove unavailable simulators", isOn: model.binding(\.modules.simulators.deleteUnavailable))
                TextField("Kept simulator name prefix", text: model.binding(\.modules.simulators.keeperPrefix))
            }
            Section("Worktrees") {
                Toggle("Enabled", isOn: model.binding(\.modules.worktrees.enabled))
                ModePicker(mode: model.binding(\.modules.worktrees.mode))
                Stepper(value: model.binding(\.modules.worktrees.idleDays), in: 0...90, step: 1) {
                    Text("Remove after \(Int(model.config.modules.worktrees.idleDays)) days without changes")
                }
                TextField("Base branches", text: Binding(
                    get: { model.config.modules.worktrees.baseBranches.joined(separator: ", ") },
                    set: { value in
                        let branches = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        model.updateConfig { $0.modules.worktrees.baseBranches = branches }
                    }
                ))
                Text("Uncommitted worktrees are only shown for review and are never removed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Disk") {
                Toggle("Enabled", isOn: model.binding(\.modules.disk.enabled))
                Stepper(value: gigabytes(\.modules.disk.warnBytes), in: 1...2000, step: 10) {
                    Text("Warn below \(Int(model.config.modules.disk.warnBytes / 1_000_000_000)) GB free")
                }
                Stepper(value: gigabytes(\.modules.disk.criticalBytes), in: 1...2000, step: 5) {
                    Text("Critical below \(Int(model.config.modules.disk.criticalBytes / 1_000_000_000)) GB free")
                }
            }
        }
        .formStyle(.grouped)
    }

    func gigabytes(_ keyPath: WritableKeyPath<HoukiConfig, Int64>) -> Binding<Double> {
        Binding(get: { Double(model.config[keyPath: keyPath]) / 1_000_000_000 },
                set: { value in model.updateConfig { $0[keyPath: keyPath] = Int64(value * 1_000_000_000) } })
    }
}

struct ModePicker: View {
    @Binding var mode: CleanupMode

    var body: some View {
        Picker("Mode", selection: $mode) {
            ForEach(CleanupMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        Text(mode.explanation).font(.caption).foregroundStyle(.secondary)
    }
}

struct ExclusionSettings: View {
    @Environment(AppModel.self) private var model
    @State private var newRuntime = ""

    var body: some View {
        Form {
            Section {
                simulatorList(\.exclusions.simulators)
                simulatorMenu("Add Simulator", keyPath: \.exclusions.simulators)
            } header: {
                Text("Simulators never removed")
            }
            Section {
                simulatorList(\.modules.simulators.designatedKeepers)
                simulatorMenu("Use Existing Simulator", keyPath: \.modules.simulators.designatedKeepers)
            } header: {
                Text("Existing simulators to keep instead of creating new ones")
            }
            Section {
                ForEach(model.config.exclusions.paths, id: \.self) { path in
                    removableRow(path) { $0.exclusions.paths.removeAll { $0 == path } }
                }
                Button("Add Folder…") { model.chooseExcludedFolder() }
            } header: {
                Text("Folders never removed")
            }
            Section {
                ForEach(model.config.exclusions.runtimes, id: \.self) { runtime in
                    removableRow(runtime) { $0.exclusions.runtimes.removeAll { $0 == runtime } }
                }
                HStack {
                    TextField("e.g. iOS 27.2", text: $newRuntime)
                    Button("Add") {
                        let value = newRuntime.trimmingCharacters(in: .whitespaces)
                        guard !value.isEmpty else { return }
                        model.updateConfig { if !$0.exclusions.runtimes.contains(value) { $0.exclusions.runtimes.append(value) } }
                        newRuntime = ""
                    }
                }
            } header: {
                Text("Runtimes never removed")
            }
        }
        .formStyle(.grouped)
        .task { await model.loadSimulatorChoices() }
    }

    @ViewBuilder
    func simulatorList(_ keyPath: WritableKeyPath<HoukiConfig, [String]>) -> some View {
        ForEach(model.config[keyPath: keyPath], id: \.self) { udid in
            let name = model.simulatorChoices.first { $0.udid == udid }?.name
            removableRow(name.map { "\($0) (\(udid))" } ?? udid) { $0[keyPath: keyPath].removeAll { $0 == udid } }
        }
    }

    func simulatorMenu(_ title: LocalizedStringKey, keyPath: WritableKeyPath<HoukiConfig, [String]>) -> some View {
        Menu(title) {
            ForEach(model.simulatorChoices, id: \.udid) { device in
                Button("\(device.name) — \(device.state)") {
                    model.updateConfig { if !$0[keyPath: keyPath].contains(device.udid) { $0[keyPath: keyPath].append(device.udid) } }
                }
            }
        }
        .disabled(model.simulatorChoices.isEmpty)
    }

    func removableRow(_ text: String, remove: @escaping (inout HoukiConfig) -> Void) -> some View {
        HStack {
            Text(text).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(role: .destructive) {
                model.updateConfig(remove)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
        }
    }
}
