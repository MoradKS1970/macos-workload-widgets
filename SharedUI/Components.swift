import SwiftUI
import WorkloadKit

// Views shared by the widget extension and the menu bar popover, which shows the same two large
// layouts live. Sizes follow design/mockups/Large.dc.html.

enum Palette {
    /// Colours for login accounts other than you and the harness, in order of UID.
    static let others: [Color] = [.pink, .mint, .yellow, .brown, .teal]

    static func color(_ user: UserGroup) -> Color {
        switch user.kind {
        case .console: return .blue
        case .harness: return .orange
        case .other: return others[user.colorSlot % others.count]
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

extension UserGroup {
    /// "Harness" for the harness account, "Sys" in tight legends, otherwise the person's name.
    var label: String { kind == .harness ? "Harness" : name }
    var shortLabel: String { kind == .system ? "Sys" : label }
}

extension WidgetSnapshot {
    func color(forUser id: String) -> Color {
        user(id).map(Palette.color) ?? Color(nsColor: .systemGray)
    }

    /// Users that show up in the current numbers or the visible history, in display order.
    var chartUsers: [UserGroup] {
        let historyIDs = Set(history.flatMap { $0.cpuByUser.values.keys })
        return users.filter { historyIDs.contains($0.id) || cpu.byUser[$0] > 0 || memory.byUser[$0] > 0 }
    }
}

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
    var height: CGFloat = 6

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
        .frame(height: height)
        .background(Palette.track)
        .clipShape(RoundedRectangle(cornerRadius: height / 2))
    }
}

/// Stacked per-user CPU bars, one per history bin, oldest on the left. Missing bins stay empty.
/// Stacked top to bottom in display order, so System sits at the bottom and the harness on top.
struct CPUHistoryChart: View {
    let bins: [HistoryBin?]
    let users: [UserGroup]

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: bins.count > 20 ? 2 : 3) {
                ForEach(Array(bins.enumerated()), id: \.offset) { _, bin in
                    VStack(spacing: 1) {
                        Spacer(minLength: 0)
                        if let bin {
                            ForEach(users) { user in
                                let h = geo.size.height * min(max(bin.cpuByUser[user], 0), 1)
                                if h >= 0.5 {
                                    Rectangle()
                                        .fill(Palette.color(user))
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

/// Single-colour bars (memory, disk, network history), scaled to the largest value or `maxValue`.
struct Sparkline: View {
    let values: [Double?]
    let color: Color
    var maxValue: Double? = nil

    var body: some View {
        let top = max(maxValue ?? (values.compactMap { $0 }.max() ?? 0), 1e-9)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    let fraction: Double = v.map { min(max($0 / top, 0), 1) } ?? 0
                    let h: CGFloat = v == nil ? 0 : max(geo.size.height * CGFloat(fraction), 1)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(color.opacity(v == nil ? 0 : 1))
                        .frame(height: h)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}

/// Legend entries "● Harness 41  ● Morad 22 …".
struct UserLegend: View {
    let users: [UserGroup]
    let values: UserValues

    var body: some View {
        HStack(spacing: 9) {
            ForEach(users) { user in
                HStack(spacing: 4) {
                    Dot(color: Palette.color(user))
                    Text("\(user.shortLabel) \(Format.percentNumber(values[user]))")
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
    var compact = false
    /// The app wrote data this widget build can't read: an old copy of the widgets is still in use.
    var versionMismatch = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: compact ? 22 : 28)).foregroundStyle(.secondary)
            Text(versionMismatch ? "Widget out of date" : "Waiting for data")
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
            Text(versionMismatch
                 ? (compact ? "Run scripts/register-widgets.sh." : "An older copy of the widgets is still registered. Run scripts/register-widgets.sh in the project folder, or remove and re-add this widget.")
                 : compact
                 ? "Open Workload Monitor in the menu bar."
                 : "Open Workload Monitor from the menu bar and install the collector. The widget updates once the app has written its first sample.")
                .font(.system(size: compact ? 11 : 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
