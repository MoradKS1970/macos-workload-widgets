import Foundation

/// Turns a raw collector sample into per-bucket numbers, harness counters and a top-process list.
public struct Aggregator: Sendable {
    public var classifier: BucketClassifier
    public var rules: HarnessRules
    public var topProcessCount: Int

    public init(classifier: BucketClassifier, rules: HarnessRules = .default, topProcessCount: Int = 7) {
        self.classifier = classifier
        self.rules = rules
        self.topProcessCount = topProcessCount
    }

    /// Per-bucket CPU as a share of the whole machine (0...1), scaled so it adds up to the tick-based
    /// total. Summing per-process time misses processes that exited during the interval, and the
    /// tick counters are the better whole-machine number, so the process sums only provide the split.
    public func cpuByBucket(_ sample: RawSample) -> BucketValues {
        var cores = BucketValues.zero
        for p in sample.processes {
            cores[classifier.bucket(for: p.uid)] += p.cpu
        }
        let total = min(max(sample.cpu.total, 0), 1)
        if cores.sum <= 0 { return BucketValues(system: total) }
        return cores.scaled(toSum: total)
    }

    public func memoryByBucket(_ sample: RawSample) -> BucketValues {
        var bytes = BucketValues.zero
        for p in sample.processes {
            bytes[classifier.bucket(for: p.uid)] += Double(p.memory)
        }
        // Footprints overlap (shared memory) and include compressed pages, so the sum can exceed
        // "Memory Used". Never show more than that.
        let used = Double(sample.memory.used)
        return bytes.sum > used ? bytes.scaled(toSum: used) : bytes
    }

    public func summarize(_ sample: RawSample, history: [CPUHistoryBin], hostName: String,
                          labels: BucketLabels) -> WidgetSnapshot {
        let cpuSplit = cpuByBucket(sample)
        var diskIO = BucketValues.zero
        var processCounts = BucketValues.zero
        var threads = 0
        for p in sample.processes {
            let b = classifier.bucket(for: p.uid)
            diskIO[b] += p.diskReadBytesPerSecond + p.diskWriteBytesPerSecond
            processCounts[b] += 1
            threads += Int(p.threads)
        }

        let available = sample.disk.volumeAvailableForImportantUsage ?? sample.disk.volumeFree
        let purgeable = available > sample.disk.volumeFree ? available - sample.disk.volumeFree : 0

        return WidgetSnapshot(
            sampledAt: sample.timestamp,
            hostName: hostName,
            bootTime: sample.bootTime,
            labels: labels,
            cpu: CPUSummary(total: min(max(sample.cpu.total, 0), 1), byBucket: cpuSplit,
                            performance: sample.cpu.performance, efficiency: sample.cpu.efficiency),
            cpuHistory: history,
            memory: MemorySummary(total: sample.memory.total, used: sample.memory.used,
                                  byBucket: memoryByBucket(sample), compressed: sample.memory.compressed,
                                  swapUsed: sample.memory.swapUsed, pressure: sample.memory.pressure),
            disk: DiskSummary(readBytesPerSecond: sample.disk.readBytesPerSecond,
                              writeBytesPerSecond: sample.disk.writeBytesPerSecond,
                              ioByBucket: diskIO, total: sample.disk.volumeTotal, free: sample.disk.volumeFree,
                              purgeable: purgeable),
            network: sample.network,
            gpuUtilization: sample.gpuUtilization,
            thermalState: sample.thermalState,
            powerWatts: sample.powerWatts,
            activity: activity(sample, processCounts: processCounts, threads: threads)
        )
    }

    func activity(_ sample: RawSample, processCounts: BucketValues, threads: Int) -> ActivitySummary {
        let byPID = Dictionary(sample.processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let harness = sample.processes.filter { classifier.bucket(for: $0.uid) == .harness }

        let agents = Self.outermost(harness.filter { HarnessRules.matches($0, rules.agentPatterns) },
                                    byPID: byPID, patterns: rules.agentPatterns)
        let builds = Self.outermost(harness.filter { HarnessRules.matches($0, rules.buildPatterns) },
                                    byPID: byPID, patterns: rules.buildPatterns)
        let vms = sample.processes.filter { HarnessRules.matches($0, rules.vmPatterns) }

        let top = sample.processes
            .sorted { $0.cpu != $1.cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }
            .prefix(topProcessCount)
            .map { p in
                TopProcess(pid: p.pid, name: Self.friendlyName(p), bucket: classifier.bucket(for: p.uid),
                           cpu: p.cpu, memory: p.memory)
            }

        return ActivitySummary(
            agentSessions: agents.count,
            buildsRunning: builds.count,
            oldestBuildStart: builds.compactMap(\.startTime).min(),
            containerVMs: vms.count,
            topProcesses: Array(top),
            processCount: sample.processes.count,
            threadCount: threads,
            processCountByBucket: processCounts,
            loadAverage: sample.loadAverage
        )
    }

    /// Keeps only processes with no ancestor that also matches, so a process tree counts once.
    static func outermost(_ matches: [ProcessStats], byPID: [Int32: ProcessStats], patterns: [String]) -> [ProcessStats] {
        matches.filter { p in
            var seen: Set<Int32> = [p.pid]
            var parent = p.ppid
            while parent > 1, !seen.contains(parent), let ancestor = byPID[parent] {
                if HarnessRules.matches(ancestor, patterns) { return false }
                seen.insert(parent)
                parent = ancestor.ppid
            }
            return true
        }
    }

    /// Shorter names for a few processes whose executable names are unhelpful in a narrow widget.
    static func friendlyName(_ p: ProcessStats) -> String {
        switch p.name {
        case "com.apple.Virtualization.VirtualMachine": return "Virtualization VM"
        case "com.apple.WebKit.WebContent": return "WebKit content"
        case "com.apple.WebKit.GPU": return "WebKit GPU"
        case "com.apple.WebKit.Networking": return "WebKit networking"
        default: return p.displayName
        }
    }
}
