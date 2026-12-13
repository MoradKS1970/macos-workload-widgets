import SwiftUI
import WorkloadKit

struct SettingsView: View {
    @EnvironmentObject private var monitor: Monitor
    @State private var launchAtLogin = DaemonManager.launchAtLogin
    @State private var agents = ""
    @State private var builds = ""
    @State private var vms = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open Workload Monitor at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, value in DaemonManager.launchAtLogin = value }
                LabeledContent("Collector", value: DaemonManager.statusText)
                HStack {
                    Button("Open Login Items settings") { DaemonManager.openLoginItemsSettings() }
                    Button("Uninstall collector") {
                        Task {
                            do {
                                try await DaemonManager.unregister()
                                message = "Collector removed."
                            } catch {
                                message = "Uninstall failed: \(error.localizedDescription)"
                            }
                        }
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }

            Section {
                TextField("Agent processes", text: $agents, axis: .vertical)
                TextField("Build processes", text: $builds, axis: .vertical)
                TextField("Container VM processes", text: $vms, axis: .vertical)
                HStack {
                    Button("Reset to defaults") { load(.default); save() }
                    Spacer()
                    Button("Save") { save() }.keyboardShortcut(.defaultAction)
                }
            } header: {
                Text("Activity counters")
            } footer: {
                Text("Comma-separated executable or script names; a trailing * matches a prefix. Agents and builds are counted for users other than you (the harness); VMs for everyone. Only the outermost process of a tree counts.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Users") {
                Text("Blue is you (\(Monitor.consoleUserLabel())). Orange is every other login account, such as the headless harness user. Grey is root, system service accounts and the kernel. Processes started with sudo count as System.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onAppear { load(monitor.rules) }
    }

    private func load(_ rules: HarnessRules) {
        agents = rules.agentPatterns.joined(separator: ", ")
        builds = rules.buildPatterns.joined(separator: ", ")
        vms = rules.vmPatterns.joined(separator: ", ")
    }

    private func save() {
        monitor.rules = HarnessRules(agentPatterns: HarnessRules.parseList(agents),
                                     buildPatterns: HarnessRules.parseList(builds),
                                     vmPatterns: HarnessRules.parseList(vms))
    }
}
