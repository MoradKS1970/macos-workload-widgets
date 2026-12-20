import SwiftUI
import WorkloadKit

/// Large "Workload" widget: the whole machine with 15 minutes of CPU history stacked by user,
/// memory split by user, disk, network, and GPU / thermal / power chips.
struct MachineLargeView: View {
    let snapshot: WidgetSnapshot
    var now: Date = Date()

    private var users: [UserGroup] { snapshot.chartUsers }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: snapshot.hostName, snapshot: snapshot, now: now, showUptime: true)
            cpu
            Divider()
            memory
            Divider()
            disk
            Divider()
            network
            Spacer(minLength: 0)
            chips
        }
    }

    private var cpu: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Caption("CPU")
                Spacer()
                Text(Format.percent(snapshot.cpu.total)).bigNumber(20)
            }
            CPUHistoryChart(bins: snapshot.historyWindow(), users: users)
                .frame(minHeight: 28, maxHeight: 46)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    UserLegend(users: users, values: snapshot.cpu.byUser)
                    Spacer(minLength: 4)
                    coreTypes
                }
                UserLegend(users: users, values: snapshot.cpu.byUser)
                UserLegend(users: Array(users.sorted { snapshot.cpu.byUser[$0] > snapshot.cpu.byUser[$1] }.prefix(3)),
                           values: snapshot.cpu.byUser)
            }
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    @ViewBuilder private var coreTypes: some View {
        if let p = snapshot.cpu.performance, let e = snapshot.cpu.efficiency {
            Text("P \(Format.percentNumber(p)) · E \(Format.percentNumber(e))")
        }
    }

    private var memory: some View {
        let m = snapshot.memory
        let total = Double(max(m.total, 1))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Caption("Memory")
                Spacer()
                HStack(spacing: 5) {
                    Dot(color: Palette.pressure(m.pressure))
                    Text("Pressure \(m.pressure.rawValue)")
                }
                .font(.system(size: 12))
            }
            SegmentBar(segments: users.map { (fraction: m.byUser[$0] / total, color: Palette.color($0)) })
            HStack {
                SubText("\(Format.memory(m.used).replacingOccurrences(of: " GB", with: "")) of \(Format.memoryTotal(m.total)) used")
                Spacer()
                SubText("Swap \(Format.memory(m.swapUsed))")
            }
        }
    }

    private var disk: some View {
        let d = snapshot.disk
        let used = d.total > d.free ? Double(d.total - d.free) / Double(max(d.total, 1)) : 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Caption("Disk")
                Spacer()
                SubText("R \(Format.rateNumber(d.readBytesPerSecond)) · W \(Format.rateNumber(d.writeBytesPerSecond)) MB/s")
            }
            SegmentBar(segments: [(fraction: used, color: Palette.disk)])
            HStack {
                SubText("\(Format.diskSize(d.free)) free of \(Format.diskSize(d.total))")
                Spacer()
                if d.purgeable > 1_000_000_000 {
                    SubText("\(Format.diskSize(d.purgeable)) purgeable")
                }
            }
        }
    }

    private var network: some View {
        HStack(alignment: .firstTextBaseline) {
            Caption("Network")
            Spacer()
            (Text("↓").foregroundColor(Palette.down)
                + Text(" \(Format.rateNumber(snapshot.network.receivedBytesPerSecond)) ")
                + Text("↑").foregroundColor(Palette.up)
                + Text(" \(Format.rateNumber(snapshot.network.sentBytesPerSecond)) ")
                + Text("MB/s").font(.system(size: 11)).foregroundColor(.secondary))
                .bigNumber(14)
        }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            if let gpu = snapshot.gpuUtilization {
                Chip { Text("GPU \(Format.percent(gpu))").monospacedDigit() }
            }
            Chip {
                Dot(color: Palette.thermal(snapshot.thermalState))
                Text("Thermal \(snapshot.thermalState.rawValue)")
            }
            if let watts = snapshot.powerWatts {
                Chip { Text("Power \(Format.watts(watts))").monospacedDigit() }
            }
        }
    }
}

#Preview("Machine") {
    MachineLargeView(snapshot: SampleData.snapshot())
        .padding(14)
        .frame(width: 344, height: 344)
}
