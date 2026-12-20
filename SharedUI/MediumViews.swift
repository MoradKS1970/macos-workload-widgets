import SwiftUI
import WorkloadKit

// Medium widgets (design/mockups/Medium.dc.html).

extension WidgetSnapshot {
    /// The 15-minute history as `groups` bars, each the average of its bins (nil where all are missing).
    func downsampledHistory(_ groups: Int, _ value: (HistoryBin) -> Double) -> [Double?] {
        let window = historyWindow()
        let size = max(window.count / max(groups, 1), 1)
        return stride(from: 0, to: window.count, by: size).map { start in
            let values = window[start..<min(start + size, window.count)].compactMap { $0.map(value) }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
    }
}

/// "Load overview": CPU, memory, disk and network side by side, each with a user split and a sparkline.
struct MediumOverviewView: View {
    let snapshot: WidgetSnapshot
    var now: Date = Date()

    var body: some View {
        let users = snapshot.chartUsers
        let m = snapshot.memory, d = snapshot.disk, n = snapshot.network
        let memTotal = Double(max(m.total, 1))
        let rxHistory = snapshot.downsampledHistory(10) { $0.receivedBytesPerSecond }
        let rxMax = max(rxHistory.compactMap { $0 }.max() ?? 0, n.receivedBytesPerSecond, 1)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(title: snapshot.hostName, snapshot: snapshot, now: now, showUptime: true)
            HStack(alignment: .top, spacing: 14) {
                column("CPU", Format.percentNumber(snapshot.cpu.total), "%",
                       segments: users.map { (fraction: snapshot.cpu.byUser[$0], color: Palette.color($0)) },
                       spark: snapshot.downsampledHistory(10) { $0.cpuTotal }, sparkMax: 1,
                       color: .orange)
                column("Memory", Format.memory(m.used).replacingOccurrences(of: " GB", with: ""), "GB",
                       segments: users.map { (fraction: m.byUser[$0] / memTotal, color: Palette.color($0)) },
                       spark: snapshot.downsampledHistory(10) { $0.memoryUsed }, sparkMax: memTotal,
                       color: .blue)
                column("Disk", Format.diskSize(d.free).components(separatedBy: " ").first ?? "",
                       Format.diskSize(d.free).components(separatedBy: " ").last ?? "GB",
                       segments: [(fraction: d.total > d.free ? Double(d.total - d.free) / Double(max(d.total, 1)) : 0,
                                   color: Palette.disk)],
                       spark: snapshot.downsampledHistory(10) { $0.diskBytesPerSecond }, sparkMax: nil,
                       color: Palette.disk)
                column("Net ↓", Format.rateNumber(n.receivedBytesPerSecond), "MB/s",
                       segments: [(fraction: n.receivedBytesPerSecond / rxMax, color: Palette.down)],
                       spark: rxHistory, sparkMax: rxMax, color: Palette.down)
            }
        }
    }

    private func column(_ label: String, _ value: String, _ unit: String, segments: [(fraction: Double, color: Color)],
                        spark: [Double?], sparkMax: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Caption(label).lineLimit(1)
            (Text(value) + Text(unit).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(.secondary))
                .bigNumber(21)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            SegmentBar(segments: segments, height: 5)
            Sparkline(values: spark, color: color, maxValue: sparkMax)
                .frame(minHeight: 20, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "By user": CPU, memory, disk I/O and process count per user.
struct MediumByUserView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let rows = rowsToShow
        let compact = rows.count > 3
        Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: compact ? 6 : 5) {
            GridRow {
                Caption("By user").gridColumnAlignment(.leading)
                Caption("CPU")
                Caption("Mem")
                Caption("Disk")
                Caption("Procs")
            }
            ForEach(rows) { user in
                GridRow {
                    HStack(spacing: 6) {
                        Dot(color: Palette.color(user))
                        Text(user.label).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Format.percent(snapshot.cpu.byUser[user])).bigNumber(13)
                    Text(Format.memory(snapshot.memory.byUser[user]))
                    Text(Format.rate(snapshot.disk.ioByUser[user]))
                    Text("\(Int(snapshot.activity.processCountByUser[user]))").foregroundStyle(.secondary)
                }
                .font(.system(size: 13))
                .monospacedDigit()
                if !compact {
                    SegmentBar(segments: [(fraction: snapshot.cpu.byUser[user], color: Palette.color(user))], height: 4)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Up to four users in display order; with more, the busiest four.
    private var rowsToShow: [UserGroup] {
        let active = snapshot.activeUsers
        guard active.count > 4 else { return active }
        let busiest = Set(active.sorted { snapshot.cpu.byUser[$0] > snapshot.cpu.byUser[$1] }.prefix(4).map(\.id))
        return active.filter { busiest.contains($0.id) }
    }
}
