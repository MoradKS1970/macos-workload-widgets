import Foundation

/// The sample values from the design mockups, for widget placeholders, the gallery preview and SwiftUI previews.
public enum SampleData {
    public static func snapshot(at now: Date = Date()) -> WidgetSnapshot {
        let harness: [Double] = [10, 12, 14, 20, 26, 30, 28, 22, 18, 24, 32, 36, 34, 30, 26, 22, 20, 28, 34, 38, 36, 30, 26, 24, 28, 32, 30, 26, 24, 24]
        let user: [Double] = [8, 9, 10, 8, 7, 9, 12, 14, 12, 10, 8, 9, 10, 12, 14, 13, 11, 9, 8, 10, 12, 13, 12, 11, 10, 12, 13, 14, 13, 13]
        let history = CPUHistory()
        let lastStart = history.binStart(for: now)
        let bins = (0..<30).map { i in
            CPUHistoryBin(start: lastStart.addingTimeInterval(-30 * Double(29 - i)),
                          byBucket: BucketValues(user: user[i] / 100 * 1.4, harness: harness[i] / 100 * 1.4,
                                                 system: Double(4 + i % 3) / 100 * 1.4))
        }
        let gb: Double = 1_073_741_824
        return WidgetSnapshot(
            sampledAt: now,
            hostName: "Mac mini",
            bootTime: now.addingTimeInterval(-(12 * 86_400 + 4 * 3_600)),
            labels: BucketLabels(user: "Morad"),
            cpu: CPUSummary(total: 0.72, byBucket: BucketValues(user: 0.22, harness: 0.41, system: 0.09),
                            performance: 0.81, efficiency: 0.44),
            cpuHistory: bins,
            memory: MemorySummary(total: UInt64(32 * gb), used: UInt64(23.4 * gb),
                                  byBucket: BucketValues(user: 0.28 * 32 * gb, harness: 0.34 * 32 * gb, system: 0.11 * 32 * gb),
                                  compressed: UInt64(2.1 * gb), swapUsed: UInt64(1.2 * gb), pressure: .normal),
            disk: DiskSummary(readBytesPerSecond: 84e6, writeBytesPerSecond: 31e6,
                              ioByBucket: BucketValues(user: 20e6, harness: 80e6, system: 15e6),
                              total: 1_000_000_000_000, free: 412_000_000_000, purgeable: 18_000_000_000),
            network: NetworkStats(receivedBytesPerSecond: 48.2e6, sentBytesPerSecond: 3.1e6),
            gpuUtilization: 0.18,
            thermalState: .nominal,
            powerWatts: 21,
            activity: ActivitySummary(
                agentSessions: 3, buildsRunning: 2, oldestBuildStart: now.addingTimeInterval(-7 * 60), containerVMs: 1,
                topProcesses: [
                    TopProcess(pid: 101, name: "swift-frontend", bucket: .harness, cpu: 2.12, memory: UInt64(1.4 * gb)),
                    TopProcess(pid: 102, name: "node · claude", bucket: .harness, cpu: 1.18, memory: UInt64(2.1 * gb)),
                    TopProcess(pid: 103, name: "Xcode", bucket: .user, cpu: 0.64, memory: UInt64(3.2 * gb)),
                    TopProcess(pid: 104, name: "Virtualization VM", bucket: .harness, cpu: 0.41, memory: UInt64(4.0 * gb)),
                    TopProcess(pid: 0, name: "kernel_task", bucket: .system, cpu: 0.23, memory: UInt64(0.4 * gb)),
                    TopProcess(pid: 105, name: "Safari", bucket: .user, cpu: 0.12, memory: UInt64(1.1 * gb)),
                    TopProcess(pid: 106, name: "WindowServer", bucket: .system, cpu: 0.08, memory: UInt64(0.6 * gb)),
                ],
                processCount: 900, threadCount: 4_812,
                processCountByBucket: BucketValues(user: 310, harness: 140, system: 450),
                loadAverage: [6.1, 5.4, 4.9]
            )
        )
    }
}
