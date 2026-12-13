import SwiftUI
import WorkloadKit

/// Menu bar host app: polls the root collector, shows the live view, and feeds the widgets.
@main
struct WorkloadMonitorApp: App {
    @StateObject private var monitor = Monitor()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(monitor)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                if let cpu = monitor.snapshot?.cpu.total {
                    Text(Format.percent(cpu)).monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(monitor)
        }
    }
}
