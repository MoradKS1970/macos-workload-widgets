import Foundation

/// What the menu bar app writes to the App Group and the widgets read. Everything is already
/// classified and summarised; the widget only formats and draws.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    /// 2: one group per user instead of three fixed buckets; history carries memory/disk/network.
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var sampledAt: Date
    public var hostName: String
    public var bootTime: Date?
    /// Every group in this sample or in the history window, in display order
    /// (harness, you, other users, system).
    public var users: [UserGroup]
    public var cpu: CPUSummary
    /// Oldest first. Each bin is `CPUHistory.binSeconds` long; the widgets show the last 30 (15 min).
    public var history: [HistoryBin]
    public var memory: MemorySummary
    public var disk: DiskSummary
    public var network: NetworkStats
    public var gpuUtilization: Double?
    public var thermalState: ThermalLevel
    public var powerWatts: Double?
    public var activity: ActivitySummary

    public init(sampledAt: Date, hostName: String, bootTime: Date?, users: [UserGroup], cpu: CPUSummary,
                history: [HistoryBin], memory: MemorySummary, disk: DiskSummary, network: NetworkStats,
                gpuUtilization: Double?, thermalState: ThermalLevel, powerWatts: Double?, activity: ActivitySummary) {
        self.schemaVersion = Self.currentSchemaVersion
        self.sampledAt = sampledAt
        self.hostName = hostName
        self.bootTime = bootTime
        self.users = users
        self.cpu = cpu
        self.history = history
        self.memory = memory
        self.disk = disk
        self.network = network
        self.gpuUtilization = gpuUtilization
        self.thermalState = thermalState
        self.powerWatts = powerWatts
        self.activity = activity
    }

    public func user(_ id: String) -> UserGroup? { users.first { $0.id == id } }

    /// Users with any activity right now (CPU, memory or processes), in display order.
    public var activeUsers: [UserGroup] {
        users.filter { cpu.byUser[$0] > 0 || memory.byUser[$0] > 0 || activity.processCountByUser[$0] > 0 }
    }

    /// The last `count` history bins ending at the sample time, nil where there is no data.
    public func historyWindow(count: Int = 30) -> [HistoryBin?] {
        let h = CPUHistory(binCount: max(count, 1), bins: history)
        return h.window(endingAt: sampledAt)
    }
}

public struct CPUSummary: Codable, Sendable, Equatable {
    /// Whole machine, 0...1.
    public var total: Double
    /// Share of the whole machine per user, 0...1. Adds up to `total`.
    public var byUser: UserValues
    public var performance: Double?
    public var efficiency: Double?
    public var logicalCores: Int

    public init(total: Double, byUser: UserValues, performance: Double?, efficiency: Double?, logicalCores: Int) {
        self.total = total
        self.byUser = byUser
        self.performance = performance
        self.efficiency = efficiency
        self.logicalCores = logicalCores
    }
}

public struct HistoryBin: Codable, Sendable, Equatable {
    public var start: Date
    /// Average share of the whole machine per user over the bin, 0...1.
    public var cpuByUser: UserValues
    /// Averages over the bin.
    public var memoryUsed: Double
    public var diskBytesPerSecond: Double
    public var receivedBytesPerSecond: Double
    public var sentBytesPerSecond: Double

    public init(start: Date, cpuByUser: UserValues, memoryUsed: Double = 0, diskBytesPerSecond: Double = 0,
                receivedBytesPerSecond: Double = 0, sentBytesPerSecond: Double = 0) {
        self.start = start
        self.cpuByUser = cpuByUser
        self.memoryUsed = memoryUsed
        self.diskBytesPerSecond = diskBytesPerSecond
        self.receivedBytesPerSecond = receivedBytesPerSecond
        self.sentBytesPerSecond = sentBytesPerSecond
    }

    public var cpuTotal: Double { cpuByUser.sum }
}

public struct MemorySummary: Codable, Sendable, Equatable {
    public var total: UInt64
    public var used: UInt64
    /// Physical footprint per user in bytes. Scaled so it never adds up to more than `used`.
    public var byUser: UserValues
    public var compressed: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure

    public init(total: UInt64, used: UInt64, byUser: UserValues, compressed: UInt64, swapUsed: UInt64,
                pressure: MemoryPressure) {
        self.total = total
        self.used = used
        self.byUser = byUser
        self.compressed = compressed
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public struct DiskSummary: Codable, Sendable, Equatable {
    public var volumeName: String?
    public var readBytesPerSecond: Double
    public var writeBytesPerSecond: Double
    /// Disk I/O per user, bytes per second (read + write).
    public var ioByUser: UserValues
    public var total: UInt64
    public var free: UInt64
    /// Space macOS can free on demand (caches, snapshots), on top of `free`.
    public var purgeable: UInt64

    public init(volumeName: String?, readBytesPerSecond: Double, writeBytesPerSecond: Double, ioByUser: UserValues,
                total: UInt64, free: UInt64, purgeable: UInt64) {
        self.volumeName = volumeName
        self.readBytesPerSecond = readBytesPerSecond
        self.writeBytesPerSecond = writeBytesPerSecond
        self.ioByUser = ioByUser
        self.total = total
        self.free = free
        self.purgeable = purgeable
    }
}

public struct ActivitySummary: Codable, Sendable, Equatable {
    public var agentSessions: Int
    public var buildsRunning: Int
    public var oldestBuildStart: Date?
    public var containerVMs: Int
    public var topProcesses: [TopProcess]
    public var processCount: Int
    public var threadCount: Int
    public var processCountByUser: UserValues
    public var loadAverage: [Double]

    public init(agentSessions: Int, buildsRunning: Int, oldestBuildStart: Date?, containerVMs: Int,
                topProcesses: [TopProcess], processCount: Int, threadCount: Int, processCountByUser: UserValues,
                loadAverage: [Double]) {
        self.agentSessions = agentSessions
        self.buildsRunning = buildsRunning
        self.oldestBuildStart = oldestBuildStart
        self.containerVMs = containerVMs
        self.topProcesses = topProcesses
        self.processCount = processCount
        self.threadCount = threadCount
        self.processCountByUser = processCountByUser
        self.loadAverage = loadAverage
    }
}

public struct TopProcess: Codable, Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    /// `UserGroup.id` of the owner.
    public var userID: String
    /// In cores, as in Activity Monitor: 2.12 = "212%".
    public var cpu: Double
    public var memory: UInt64

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, userID: String, cpu: Double, memory: UInt64) {
        self.pid = pid
        self.name = name
        self.userID = userID
        self.cpu = cpu
        self.memory = memory
    }
}
