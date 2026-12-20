import ServiceManagement
import SwiftUI
import WorkloadKit

/// The menu bar popover: the two large widget layouts, live, plus collector status and controls.
struct MenuView: View {
    @EnvironmentObject private var monitor: Monitor
    @State private var page = Page.machine
    @State private var installError: String?

    enum Page: String, CaseIterable, Identifiable {
        case machine = "Machine", activity = "Activity", users = "Users"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $page) {
                ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                if let snapshot = monitor.snapshot {
                    switch page {
                    case .machine: MachineLargeView(snapshot: snapshot)
                    case .activity: ActivityLargeView(snapshot: snapshot)
                    case .users:
                        VStack(alignment: .leading, spacing: 14) {
                            MediumByUserView(snapshot: snapshot)
                                .frame(height: 150)
                            Divider()
                            MediumOverviewView(snapshot: snapshot)
                                .frame(height: 140)
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    NoDataView(title: "Workload Monitor")
                }
            }
            .frame(width: 316, height: 330)
            .padding(14)
            // An opaque card, composited on its own: on the translucent menu bar panel the user
            // colours were otherwise blended with the desktop behind it and looked washed out.
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            .compositingGroup()

            status

            Divider()
            HStack {
                SettingsLink { Text("Settings…") }
                Button("Refresh widgets") { monitor.refreshWidgetsNow() }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .frame(width: 368)
        .onChange(of: monitor.collectorState) { _, _ in
            // Drop a stale install error once the collector is approved and running.
            if DaemonManager.status == .enabled { installError = nil }
        }
    }

    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text("Collector: \(monitor.collectorState)").font(.callout)
            }
            if let error = monitor.lastError {
                Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let installError, DaemonManager.status != .enabled {
                Text(installError).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if !monitor.storeAvailable {
                Text("The App Group container is not available, so the widgets can't receive data. Build with a signing team set (see docs/building.md).")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            switch DaemonManager.status {
            case .notRegistered, .notFound:
                Button("Install collector…") {
                    do {
                        try DaemonManager.register()
                        installError = nil
                    } catch {
                        // register() throws "Operation not permitted" when macOS wants the admin's
                        // approval first; the approval button below covers that case.
                        installError = DaemonManager.status == .requiresApproval
                            ? nil : "Install failed: \(error.localizedDescription)"
                    }
                    monitor.tick()
                }
            case .requiresApproval:
                Button("Approve in System Settings…") { DaemonManager.openLoginItemsSettings() }
            default:
                EmptyView()
            }
        }
    }

    private var statusColor: Color {
        if monitor.lastError == nil && monitor.snapshot != nil { return .green }
        return DaemonManager.status == .enabled ? .orange : .red
    }
}
