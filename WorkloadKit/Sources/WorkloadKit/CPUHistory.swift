import Foundation

/// Rolling per-bucket CPU history in fixed-length bins (30 s × 30 bins = 15 minutes by default).
/// The menu bar app feeds it every sample and stores the bins in the widget snapshot, so a widget
/// that WidgetKit only refreshes every few minutes still draws a continuous chart.
public struct CPUHistory: Codable, Sendable, Equatable {
    public var binSeconds: TimeInterval
    public var binCount: Int
    public private(set) var bins: [CPUHistoryBin]
    /// Samples accumulated in the newest bin, for the running average.
    private var samplesInLastBin: Int

    public init(binSeconds: TimeInterval = 30, binCount: Int = 30, bins: [CPUHistoryBin] = []) {
        self.binSeconds = binSeconds
        self.binCount = binCount
        self.bins = Array(bins.suffix(binCount))
        self.samplesInLastBin = bins.isEmpty ? 0 : 1
    }

    func binStart(for date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / binSeconds).rounded(.down) * binSeconds)
    }

    public mutating func add(_ values: BucketValues, at date: Date) {
        let start = binStart(for: date)
        if let last = bins.last, last.start == start {
            let n = Double(samplesInLastBin)
            var avg = last.byBucket
            for b in Bucket.allCases {
                avg[b] = (avg[b] * n + values[b]) / (n + 1)
            }
            bins[bins.count - 1].byBucket = avg
            samplesInLastBin += 1
        } else if bins.last.map({ start > $0.start }) ?? true {
            bins.append(CPUHistoryBin(start: start, byBucket: values))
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
    public func window(endingAt now: Date) -> [CPUHistoryBin?] {
        let lastStart = binStart(for: now)
        let byStart = Dictionary(bins.map { ($0.start, $0) }, uniquingKeysWith: { _, b in b })
        return (0..<binCount).reversed().map { i in
            byStart[lastStart.addingTimeInterval(-binSeconds * Double(i))]
        }
    }
}
