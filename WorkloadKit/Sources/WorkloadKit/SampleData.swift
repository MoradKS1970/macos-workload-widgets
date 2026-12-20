import Foundation

/// The sample values from the design mockups, for widget placeholders, the gallery preview and SwiftUI previews.
public enum SampleData {
    public static let morad = UserGroup(id: "uid:501", uid: 501, name: "Morad", kind: .console)
    public static let harness = UserGroup(id: "uid:502", uid: 502, name: "Harness", kind: .harness)
    public static let guest = UserGroup(id: "uid:503", uid: 503, name: "Guest", kind: .other, colorSlot: 0)

    /// - Parameter withGuest: adds a third login account, to preview the one-colour-per-user layout.
    public static func snapshot(at now: Date = Date(), withGuest: Bool = false) -> WidgetSnapshot {
        let h = harness.id, m = morad.id, s = UserGroup.systemID, g = guest.id
        let harnessCPU: [Double] = [10, 12, 14, 20, 26, 30, 28, 22, 18, 24, 32, 36, 34, 30, 26, 22, 20, 28, 34, 38, 36, 30, 26, 24, 28, 32, 30, 26, 24, 24]
        let userCPU: [Double] = [8, 9, 10, 8, 7, 9, 12, 14, 12, 10, 8, 9, 10, 12, 14, 13, 11, 9, 8, 10, 12, 13, 12, 11, 10, 12, 13, 14, 13, 13]
        let net: [Double] = [22, 30, 45, 60, 52, 70, 85, 64, 78, 82]
        let lastStart = CPUHistory().binStart(for: now)
        let gb: Double = 1_073_741_824
        let bins = (0..<30).map { i -> HistoryBin in
            var cpu = UserValues([h: harnessCPU[i] / 100 * 1.4, m: userCPU[i] / 100 * 1.4, s: Double(4 + i % 3) / 100 * 1.4])
            if withGuest && i > 18 { cpu[g] = 0.04 }
            return HistoryBin(start: lastStart.addingTimeInterval(-30 * Double(29 - i)), cpuByUser: cpu,
                              memoryUsed: (19 + Double(i) * 0.15) * gb,
                              diskBytesPerSecond: Double([20, 35, 80, 60, 30, 25, 70, 90, 50, 40][i % 10]) * 1.3e6,
                              receivedBytesPerSecond: net[i % 10] * 0.6e6,
                              sentBytesPerSecond: net[(i + 3) % 10] * 0.04e6)
        }
        var cpuNow = UserValues([h: 0.41, m: 0.22, s: 0.09])
        var mem = UserValues([h: 0.34 * 32 * gb, m: 0.28 * 32 * gb, s: 0.11 * 32 * gb])
        var io = UserValues([h: 20e6, m: 4e6, s: 7e6])
        var procs = UserValues([h: 312, m: 187, s: 401])
        var users = [harness, morad, UserGroup.system]
        if withGuest {
            cpuNow[g] = 0.04; mem[g] = 1.5 * gb; io[g] = 1e6; procs[g] = 96
            users = [harness, morad, guest, UserGroup.system]
        }
        return WidgetSnapshot(
            sampledAt: now,
            hostName: "Mac mini",
            bootTime: now.addingTimeInterval(-(12 * 86_400 + 4 * 3_600)),
            users: users,
            cpu: CPUSummary(total: cpuNow.sum, byUser: cpuNow, performance: 0.81, efficiency: 0.44, logicalCores: 14),
            history: bins,
            memory: MemorySummary(total: UInt64(32 * gb), used: UInt64(23.4 * gb), byUser: mem,
                                  compressed: UInt64(3.1 * gb), swapUsed: UInt64(1.2 * gb), pressure: .normal),
            disk: DiskSummary(volumeName: "Macintosh HD", readBytesPerSecond: 84e6, writeBytesPerSecond: 31e6,
                              ioByUser: io, total: 1_000_000_000_000, free: 412_000_000_000, purgeable: 18_000_000_000),
            network: NetworkStats(receivedBytesPerSecond: 48.2e6, sentBytesPerSecond: 3.1e6),
            gpuUtilization: 0.18,
            thermalState: .nominal,
            powerWatts: 21,
            activity: ActivitySummary(
                agentSessions: 3, buildsRunning: 2, oldestBuildStart: now.addingTimeInterval(-7 * 60), containerVMs: 1,
                topProcesses: [
                    TopProcess(pid: 101, name: "swift-frontend", userID: h, cpu: 2.12, memory: UInt64(1.4 * gb)),
                    TopProcess(pid: 102, name: "node · claude", userID: h, cpu: 1.18, memory: UInt64(2.1 * gb)),
                    TopProcess(pid: 103, name: "Xcode", userID: m, cpu: 0.64, memory: UInt64(3.2 * gb)),
                    TopProcess(pid: 104, name: "Virtualization VM", userID: h, cpu: 0.41, memory: UInt64(4.0 * gb)),
                    TopProcess(pid: 0, name: "kernel_task", userID: s, cpu: 0.23, memory: UInt64(0.4 * gb)),
                    TopProcess(pid: 105, name: "Safari", userID: m, cpu: 0.12, memory: UInt64(1.1 * gb)),
                    TopProcess(pid: 106, name: "WindowServer", userID: s, cpu: 0.08, memory: UInt64(0.6 * gb)),
                ],
                processCount: Int(procs.sum), threadCount: 4_812, processCountByUser: procs,
                loadAverage: [6.1, 5.8, 4.9]
            )
        )
    }
}
