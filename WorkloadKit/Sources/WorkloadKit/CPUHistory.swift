import Foundation

/// Rolling history in fixed-length bins (30 s × 30 bins = 15 minutes by default): CPU per user,
/// plus memory, disk and network for the sparklines. The menu bar app feeds it every sample and
/// stores the bins in the widget snapshot, so a widget that WidgetKit only refreshes every few
/// minutes still draws a continuous chart.
public struct CPUHistory: Codable, Sendable, Equatable {
    public var binSeconds: TimeInterval
    public var binCount: Int
    public private(set) var bins: [HistoryBin]
    /// Samples accumulated in the newest bin, for the running average.
    private var samplesInLastBin: Int

    public init(binSeconds: TimeInterval = 30, binCount: Int = 30, bins: [HistoryBin] = []) {
        self.binSeconds = binSeconds
        self.binCount = binCount
        self.bins = Array(bins.suffix(binCount))
        self.samplesInLastBin = bins.isEmpty ? 0 : 1
    }

    func binStart(for date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / binSeconds).rounded(.down) * binSeconds)
    }

    /// Adds one sample. `point.start` is ignored; the bin is chosen from `date`.
    public mutating func add(_ point: HistoryBin, at date: Date) {
        let start = binStart(for: date)
        if let last = bins.last, last.start == start {
            let n = Double(samplesInLastBin)
            func avg(_ old: Double, _ new: Double) -> Double { (old * n + new) / (n + 1) }
            var merged = last
            var cpu = UserValues()
            for id in Set(last.cpuByUser.values.keys).union(point.cpuByUser.values.keys) {
                cpu[id] = avg(last.cpuByUser[id], point.cpuByUser[id])
            }
            merged.cpuByUser = cpu
            merged.memoryUsed = avg(last.memoryUsed, point.memoryUsed)
            merged.diskBytesPerSecond = avg(last.diskBytesPerSecond, point.diskBytesPerSecond)
            merged.receivedBytesPerSecond = avg(last.receivedBytesPerSecond, point.receivedBytesPerSecond)
            merged.sentBytesPerSecond = avg(last.sentBytesPerSecond, point.sentBytesPerSecond)
            bins[bins.count - 1] = merged
            samplesInLastBin += 1
        } else if bins.last.map({ start > $0.start }) ?? true {
            var p = point
            p.start = start
            bins.append(p)
            samplesInLastBin = 1
        }
        // Samples older than the newest bin (clock changes) are ignored.
        prune(now: date)
    }

    /// Drops bins that fall outside the window ending at `now`.
    public mutating func prune(now: Date) {
        let oldest = binStart(for: now).addingTimeInterval(-binSeconds * Double(binCount - 1))
        bins.removeAll { $0.start < oldest || $0.start > now }
        if bins.count > binCount { bins.removeFirst(bins.count - binCount) }
    }

    /// Exactly `binCount` bins ending at `now`'s bin, oldest first, with gaps (app not running,
    /// Mac asleep) filled with nil so a chart can leave them empty.
    public func window(endingAt now: Date) -> [HistoryBin?] {
        let lastStart = binStart(for: now)
        let byStart = Dictionary(bins.map { ($0.start, $0) }, uniquingKeysWith: { _, b in b })
        return (0..<binCount).reversed().map { i in
            byStart[lastStart.addingTimeInterval(-binSeconds * Double(i))]
        }
    }

    /// User ids that appear anywhere in the history.
    public var userIDs: Set<String> {
        Set(bins.flatMap { $0.cpuByUser.values.keys })
    }
}
