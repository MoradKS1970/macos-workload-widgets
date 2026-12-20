import SwiftUI
import WorkloadKit

/// Large "Activity" widget: harness counters and the busiest processes, coloured by owner.
struct ActivityLargeView: View {
    let snapshot: WidgetSnapshot
    var now: Date = Date()

    private var activity: ActivitySummary { snapshot.activity }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: "Activity", snapshot: snapshot, now: now)
            HStack(spacing: 8) {
                tile(activity.agentSessions, activity.agentSessions == 1 ? "Agent session" : "Agent sessions")
                tile(activity.buildsRunning, "Builds running", extra: oldestBuild)
                tile(activity.containerVMs, activity.containerVMs == 1 ? "Container VM" : "Container VMs")
            }
            HStack {
                Caption("Top processes")
                Spacer()
                Caption("CPU").frame(width: 38, alignment: .trailing)
                Caption("Mem").frame(width: 54, alignment: .trailing)
            }
            .padding(.top, 4)
            VStack(spacing: 4) {
                ForEach(activity.topProcesses) { p in
                    row(p)
                }
            }
            Spacer(minLength: 0)
            HStack {
                SubText("\(Format.count(activity.processCount)) processes · \(Format.count(activity.threadCount)) threads")
                Spacer()
                if let load = activity.loadAverage.first {
                    SubText(String(format: "Load %.1f", load))
                }
            }
        }
    }

    private var oldestBuild: String? {
        guard activity.buildsRunning > 0, let start = activity.oldestBuildStart else { return nil }
        return Format.duration(snapshot.sampledAt.timeIntervalSince(start))
    }

    private func tile(_ n: Int, _ label: String, extra: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(n)").bigNumber(22)
                if let extra { SubText(extra) }
            }
            SubText(label)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.tile, in: RoundedRectangle(cornerRadius: 12))
    }

    private func row(_ p: TopProcess) -> some View {
        HStack(spacing: 7) {
            Dot(color: snapshot.color(forUser: p.userID))
            Text(p.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(Format.processCPU(p.cpu)).frame(width: 38, alignment: .trailing)
            Text(Format.memory(p.memory)).foregroundStyle(.secondary).lineLimit(1).frame(width: 54, alignment: .trailing)
        }
        .font(.system(size: 12))
        .monospacedDigit()
    }
}

#Preview("Activity") {
    ActivityLargeView(snapshot: SampleData.snapshot())
        .padding(14)
        .frame(width: 344, height: 344)
}
