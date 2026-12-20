import Foundation

/// Turns a raw collector sample into per-user numbers, harness counters and a top-process list.
public struct Aggregator: Sendable {
    public var classifier: UserClassifier
    public var rules: HarnessRules
    public var topProcessCount: Int

    public init(classifier: UserClassifier, rules: HarnessRules = .default, topProcessCount: Int = 7) {
        self.classifier = classifier
        self.rules = rules
        self.topProcessCount = topProcessCount
    }

    /// Login accounts in the sample; every other UID belongs to `UserGroup.system`.
    public func groups(_ sample: RawSample) -> [UInt32: UserGroup] {
        classifier.groups(for: sample.processes)
    }

    static func groupID(_ uid: UInt32, _ groups: [UInt32: UserGroup]) -> String {
        groups[uid]?.id ?? UserGroup.systemID
    }

    /// Per-user CPU as a share of the whole machine (0...1), scaled so it adds up to the tick-based
    /// total. Summing per-process time misses processes that exited during the interval, and the
    /// tick counters are the better whole-machine number, so the process sums only provide the split.
    public func cpuByUser(_ sample: RawSample, groups: [UInt32: UserGroup]) -> UserValues {
        var cores = UserValues()
        for p in sample.processes {
            cores[Self.groupID(p.uid, groups)] += p.cpu
        }
        let total = min(max(sample.cpu.total, 0), 1)
        if cores.sum <= 0 { return UserValues([UserGroup.systemID: total]) }
        return cores.scaled(toSum: total)
    }

    public func memoryByUser(_ sample: RawSample, groups: [UInt32: UserGroup]) -> UserValues {
        var bytes = UserValues()
        for p in sample.processes {
            bytes[Self.groupID(p.uid, groups)] += Double(p.memory)
        }
        // Footprints overlap (shared memory) and include compressed pages, so the sum can exceed
        // "Memory Used". Never show more than that.
        let used = Double(sample.memory.used)
        return bytes.sum > used ? bytes.scaled(toSum: used) : bytes
    }

    /// One history point for `CPUHistory.add`.
    public func historyPoint(_ sample: RawSample, groups: [UInt32: UserGroup]) -> HistoryBin {
        HistoryBin(start: sample.timestamp, cpuByUser: cpuByUser(sample, groups: groups),
                   memoryUsed: Double(sample.memory.used),
                   diskBytesPerSecond: sample.disk.readBytesPerSecond + sample.disk.writeBytesPerSecond,
                   receivedBytesPerSecond: sample.network.receivedBytesPerSecond,
                   sentBytesPerSecond: sample.network.sentBytesPerSecond)
    }

    /// - Parameter knownUsers: groups seen earlier, so users that only appear in the history keep
    ///   their name and colour.
    public func summarize(_ sample: RawSample, groups: [UInt32: UserGroup], history: [HistoryBin],
                          knownUsers: [String: UserGroup] = [:], hostName: String) -> WidgetSnapshot {
        var diskIO = UserValues()
        var processCounts = UserValues()
        var threads = 0
        for p in sample.processes {
            let id = Self.groupID(p.uid, groups)
            diskIO[id] += p.diskReadBytesPerSecond + p.diskWriteBytesPerSecond
            processCounts[id] += 1
            threads += Int(p.threads)
        }

        var users: [String: UserGroup] = [UserGroup.systemID: .system]
        let historyIDs = Set(history.flatMap { $0.cpuByUser.values.keys })
        for id in historyIDs { if let g = knownUsers[id] { users[id] = g } }
        for g in groups.values { users[g.id] = g }

        let available = sample.disk.volumeAvailableForImportantUsage ?? sample.disk.volumeFree
        let purgeable = available > sample.disk.volumeFree ? available - sample.disk.volumeFree : 0

        return WidgetSnapshot(
            sampledAt: sample.timestamp,
            hostName: hostName,
            bootTime: sample.bootTime,
            users: users.values.sorted(by: UserGroup.displayOrder),
            cpu: CPUSummary(total: min(max(sample.cpu.total, 0), 1), byUser: cpuByUser(sample, groups: groups),
                            performance: sample.cpu.performance, efficiency: sample.cpu.efficiency,
                            logicalCores: sample.cpu.logicalCores),
            history: history,
            memory: MemorySummary(total: sample.memory.total, used: sample.memory.used,
                                  byUser: memoryByUser(sample, groups: groups), compressed: sample.memory.compressed,
                                  swapUsed: sample.memory.swapUsed, pressure: sample.memory.pressure),
            disk: DiskSummary(volumeName: sample.disk.volumeName,
                              readBytesPerSecond: sample.disk.readBytesPerSecond,
                              writeBytesPerSecond: sample.disk.writeBytesPerSecond,
                              ioByUser: diskIO, total: sample.disk.volumeTotal, free: sample.disk.volumeFree,
                              purgeable: purgeable),
            network: sample.network,
            gpuUtilization: sample.gpuUtilization,
            thermalState: sample.thermalState,
            powerWatts: sample.powerWatts,
            activity: activity(sample, groups: groups, processCounts: processCounts, threads: threads)
        )
    }

    func activity(_ sample: RawSample, groups: [UInt32: UserGroup], processCounts: UserValues, threads: Int) -> ActivitySummary {
        let byPID = Dictionary(sample.processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let harness = sample.processes.filter { groups[$0.uid]?.kind == .harness }

        let agents = Self.outermost(harness.filter { HarnessRules.matches($0, rules.agentPatterns) },
                                    byPID: byPID, patterns: rules.agentPatterns)
        let builds = Self.outermost(harness.filter { HarnessRules.matches($0, rules.buildPatterns) },
                                    byPID: byPID, patterns: rules.buildPatterns)
        let vms = sample.processes.filter { HarnessRules.matches($0, rules.vmPatterns) }

        let top = sample.processes
            .sorted { $0.cpu != $1.cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }
            .prefix(topProcessCount)
            .map { p in
                TopProcess(pid: p.pid, name: Self.friendlyName(p), userID: Self.groupID(p.uid, groups),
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
            processCountByUser: processCounts,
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
