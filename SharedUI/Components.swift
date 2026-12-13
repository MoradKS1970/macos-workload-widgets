import SwiftUI
import WorkloadKit

// Views shared by the widget extension and the menu bar popover, which shows the same two large
// layouts live. Sizes follow design/mockups/Large.dc.html.

enum Palette {
    static func color(_ bucket: Bucket) -> Color {
        switch bucket {
        case .user: return .blue
        case .harness: return .orange
        case .system: return Color(nsColor: .systemGray)
        }
    }

    static let disk = Color.indigo
    static let down = Color.cyan
    static let up = Color.purple
    static let tile = Color.primary.opacity(0.06)
    static let track = Color.primary.opacity(0.09)

    static func pressure(_ p: MemoryPressure) -> Color {
        switch p {
        case .normal: return .green
        case .warning: return .yellow
        case .critical: return .red
        case .unknown: return .gray
        }
    }

    static func thermal(_ t: ThermalLevel) -> Color {
        switch t {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        case .unknown: return .gray
        }
    }
}

/// Bars stack from the bottom: system, then the console user, then the harness on top.
let chartStackOrder: [Bucket] = [.harness, .user, .system]
/// Legend order in the mockups: harness first.
let legendOrder: [Bucket] = [.harness, .user, .system]

struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(.secondary)
    }
}

struct SubText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

struct Dot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
}

extension Text {
    func bigNumber(_ size: CGFloat) -> Text {
        font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
    }
}

/// A thin horizontal bar made of coloured segments, each a fraction (0...1) of the full width.
struct SegmentBar: View {
    let segments: [(fraction: Double, color: Color)]

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, s in
                    if s.fraction > 0.002 {
                        Rectangle().fill(s.color)
                            .frame(width: max(1, geo.size.width * min(s.fraction, 1)))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 6)
        .background(Palette.track)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// Stacked per-user CPU bars, one per history bin, oldest on the left. Missing bins stay empty.
struct CPUHistoryChart: View {
    let bins: [CPUHistoryBin?]

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(bins.enumerated()), id: \.offset) { _, bin in
                    VStack(spacing: 1) {
                        Spacer(minLength: 0)
                        if let bin {
                            ForEach(chartStackOrder, id: \.self) { bucket in
                                let h = geo.size.height * min(max(bin.byBucket[bucket], 0), 1)
                                if h >= 0.5 {
                                    Rectangle()
                                        .fill(Palette.color(bucket))
                                        .frame(height: h)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5))
                }
            }
        }
    }
}

struct Chip<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 5) { content }
            .font(.system(size: 11))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.tile, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Header line: title on the left, "up 12d 4h · 22:05" on the right; flags stale data.
struct WidgetHeader: View {
    let title: String
    let snapshot: WidgetSnapshot
    let now: Date
    var showUptime = false

    static let staleAfter: TimeInterval = 5 * 60

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 6)
            Text(trailing)
                .font(.system(size: 11))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(isStale ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
        }
    }

    var isStale: Bool { now.timeIntervalSince(snapshot.sampledAt) > Self.staleAfter }

    var trailing: String {
        var parts: [String] = []
        if showUptime, let boot = snapshot.bootTime {
            parts.append("up " + Format.duration(snapshot.sampledAt.timeIntervalSince(boot)))
        }
        let time = snapshot.sampledAt.formatted(date: .omitted, time: .shortened)
        parts.append(isStale ? "last data \(time)" : time)
        return parts.joined(separator: " · ")
    }
}

struct NoDataView: View {
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 28)).foregroundStyle(.secondary)
            Text("Waiting for data").font(.system(size: 15, weight: .semibold))
            Text("Open Workload Monitor from the menu bar and install the collector. The widget updates once the app has written its first sample.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
