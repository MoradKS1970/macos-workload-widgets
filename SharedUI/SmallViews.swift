import SwiftUI
import WorkloadKit

// Small widgets (design/mockups/Main.dc.html): one metric each, split by user.

struct SmallHeader: View {
    let title: String
    var trailing: String? = nil
    var dot: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            Caption(title)
            Spacer(minLength: 4)
            if let dot { Dot(color: dot) }
            if let trailing {
                Text(trailing).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// Ring split by user: each user's share of the whole machine, the rest is the empty track.
struct UserRing: View {
    let users: [UserGroup]
    let values: UserValues
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: lineWidth)
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                Circle()
                    .trim(from: seg.from, to: seg.to)
                    .stroke(seg.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            }
        }
        .rotationEffect(.degrees(-90))
    }

    private var segments: [(from: CGFloat, to: CGFloat, color: Color)] {
        var start = 0.0
        var result: [(CGFloat, CGFloat, Color)] = []
        for user in users {
            let v = min(max(values[user], 0), 1 - start)
            guard v > 0.002 else { continue }
            // A hairline gap between segments, as in the mockup.
            result.append((CGFloat(start), CGFloat(start + max(v - 0.006, 0.001)), Palette.color(user)))
            start += v
        }
        return result
    }
}

struct SmallCPUView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let users = snapshot.chartUsers.filter { snapshot.cpu.byUser[$0] > 0 }
        VStack(alignment: .leading, spacing: 8) {
            SmallHeader(title: "CPU", trailing: "\(snapshot.cpu.logicalCores) cores")
            HStack(spacing: 12) {
                ZStack {
                    UserRing(users: users, values: snapshot.cpu.byUser)
                    Text(Format.percent(snapshot.cpu.total)).bigNumber(19)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(users.prefix(4)) { user in
                        HStack(spacing: 6) {
                            Dot(color: Palette.color(user))
                            SubText(Format.percent(snapshot.cpu.byUser[user]))
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            SubText("Load " + snapshot.activity.loadAverage.map { String(format: "%.1f", $0) }.joined(separator: " · "))
        }
    }
}

struct SmallMemoryView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let m = snapshot.memory
        VStack(alignment: .leading, spacing: 8) {
            SmallHeader(title: "Memory", trailing: m.pressure.rawValue.capitalized, dot: Palette.pressure(m.pressure))
            (Text(Format.memory(m.used).replacingOccurrences(of: " GB", with: ""))
                + Text(" / \(Format.memoryTotal(m.total))").font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(.secondary))
                .bigNumber(30)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            SegmentBar(segments: snapshot.chartUsers.map {
                (fraction: m.byUser[$0] / Double(max(m.total, 1)), color: Palette.color($0))
            })
            Spacer(minLength: 0)
            SubText("Compressed \(Format.memory(m.compressed))")
            SubText("Swap \(Format.memory(m.swapUsed))")
        }
    }
}

struct SmallDiskView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let d = snapshot.disk
        let used = d.total > d.free ? Double(d.total - d.free) / Double(max(d.total, 1)) : 0
        let io = max(d.ioByUser.sum, 1)
        VStack(alignment: .leading, spacing: 8) {
            SmallHeader(title: "Disk", trailing: d.volumeName)
            (Text(Format.diskSize(d.free).components(separatedBy: " ").first ?? "")
                + Text(" \(Format.diskSize(d.free).components(separatedBy: " ").last ?? "GB") free")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(.secondary))
                .bigNumber(30)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            SegmentBar(segments: [(fraction: used, color: Palette.disk)])
            Spacer(minLength: 0)
            SubText("R \(Format.rateNumber(d.readBytesPerSecond)) · W \(Format.rateNumber(d.writeBytesPerSecond)) MB/s")
            SegmentBar(segments: snapshot.chartUsers.map { (fraction: d.ioByUser[$0] / io, color: Palette.color($0)) },
                       height: 5)
        }
    }
}

struct SmallNetworkView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let n = snapshot.network
        VStack(alignment: .leading, spacing: 6) {
            SmallHeader(title: "Network")
            VStack(alignment: .leading, spacing: 2) {
                rate("↓", n.receivedBytesPerSecond, Palette.down)
                rate("↑", n.sentBytesPerSecond, Palette.up)
            }
            Sparkline(values: snapshot.historyWindow(count: 15).map { $0?.receivedBytesPerSecond }, color: Palette.down)
                .frame(maxHeight: .infinity)
            SubText("Last 15 min")
        }
    }

    private func rate(_ arrow: String, _ value: Double, _ color: Color) -> some View {
        (Text(arrow).foregroundColor(color)
            + Text(" \(Format.rateNumber(value))")
            + Text(" MB/s").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(.secondary))
            .bigNumber(22)
            .lineLimit(1)
    }
}

/// "Who's busy": the users using the most CPU right now.
struct SmallWhoView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let ranked = snapshot.users
            .filter { snapshot.cpu.byUser[$0] > 0 || $0.kind != .system }
            .sorted { snapshot.cpu.byUser[$0] > snapshot.cpu.byUser[$1] }
            .prefix(3)
        VStack(alignment: .leading, spacing: 8) {
            SmallHeader(title: "Who’s busy", trailing: "CPU")
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(ranked)) { user in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Dot(color: Palette.color(user))
                            Text(user.label).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Format.percent(snapshot.cpu.byUser[user])).bigNumber(12)
                        }
                        SegmentBar(segments: [(fraction: snapshot.cpu.byUser[user], color: Palette.color(user))], height: 5)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}
