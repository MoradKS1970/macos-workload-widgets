import Foundation

/// What the menu bar app writes to the App Group and the widgets read. Everything is already
/// classified and summarised; the widget only formats and draws.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var sampledAt: Date
    public var hostName: String
    public var bootTime: Date?
    public var labels: BucketLabels
    public var cpu: CPUSummary
    /// Oldest first. Each bin is `CPUHistory.binSeconds` long; the large widget shows the last 30 (15 min).
    public var cpuHistory: [CPUHistoryBin]
    public var memory: MemorySummary
    public var disk: DiskSummary
    public var network: NetworkStats
    public var gpuUtilization: Double?
    public var thermalState: ThermalLevel
    public var powerWatts: Double?
    public var activity: ActivitySummary

    public init(sampledAt: Date, hostName: String, bootTime: Date?, labels: BucketLabels, cpu: CPUSummary,
                cpuHistory: [CPUHistoryBin], memory: MemorySummary, disk: DiskSummary, network: NetworkStats,
                gpuUtilization: Double?, thermalState: ThermalLevel, powerWatts: Double?, activity: ActivitySummary) {
        self.schemaVersion = Self.currentSchemaVersion
        self.sampledAt = sampledAt
        self.hostName = hostName
        self.bootTime = bootTime
        self.labels = labels
        self.cpu = cpu
        self.cpuHistory = cpuHistory
        self.memory = memory
        self.disk = disk
        self.network = network
        self.gpuUtilization = gpuUtilization
        self.thermalState = thermalState
        self.powerWatts = powerWatts
        self.activity = activity
    }
}

public struct CPUSummary: Codable, Sendable, Equatable {
    /// Whole machine, 0...1.
    public var total: Double
    /// Share of the whole machine per bucket, 0...1. Adds up to `total`.
    public var byBucket: BucketValues
    public var performance: Double?
    public var efficiency: Double?

    public init(total: Double, byBucket: BucketValues, performance: Double?, efficiency: Double?) {
        self.total = total
        self.byBucket = byBucket
        self.performance = performance
        self.efficiency = efficiency
    }
}

public struct CPUHistoryBin: Codable, Sendable, Equatable {
    public var start: Date
    /// Average share of the whole machine per bucket over the bin, 0...1.
    public var byBucket: BucketValues

    public init(start: Date, byBucket: BucketValues) {
        self.start = start
        self.byBucket = byBucket
    }
}

public struct MemorySummary: Codable, Sendable, Equatable {
    public var total: UInt64
    public var used: UInt64
    /// Physical footprint per bucket in bytes. Scaled so it never adds up to more than `used`.
    public var byBucket: BucketValues
    public var compressed: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure

    public init(total: UInt64, used: UInt64, byBucket: BucketValues, compressed: UInt64, swapUsed: UInt64,
                pressure: MemoryPressure) {
        self.total = total
        self.used = used
        self.byBucket = byBucket
        self.compressed = compressed
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public struct DiskSummary: Codable, Sendable, Equatable {
    public var readBytesPerSecond: Double
    public var writeBytesPerSecond: Double
    /// Disk I/O per bucket, bytes per second (read + write).
    public var ioByBucket: BucketValues
    public var total: UInt64
    public var free: UInt64
    /// Space macOS can free on demand (caches, snapshots), on top of `free`.
    public var purgeable: UInt64

    public init(readBytesPerSecond: Double, writeBytesPerSecond: Double, ioByBucket: BucketValues, total: UInt64,
                free: UInt64, purgeable: UInt64) {
        self.readBytesPerSecond = readBytesPerSecond
        self.writeBytesPerSecond = writeBytesPerSecond
        self.ioByBucket = ioByBucket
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
    public var processCountByBucket: BucketValues
    public var loadAverage: [Double]

    public init(agentSessions: Int, buildsRunning: Int, oldestBuildStart: Date?, containerVMs: Int,
                topProcesses: [TopProcess], processCount: Int, threadCount: Int, processCountByBucket: BucketValues,
                loadAverage: [Double]) {
        self.agentSessions = agentSessions
        self.buildsRunning = buildsRunning
        self.oldestBuildStart = oldestBuildStart
        self.containerVMs = containerVMs
        self.topProcesses = topProcesses
        self.processCount = processCount
        self.threadCount = threadCount
        self.processCountByBucket = processCountByBucket
        self.loadAverage = loadAverage
    }
}

public struct TopProcess: Codable, Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    public var bucket: Bucket
    /// In cores, as in Activity Monitor: 2.12 = "212%".
    public var cpu: Double
    public var memory: UInt64

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, bucket: Bucket, cpu: Double, memory: UInt64) {
        self.pid = pid
        self.name = name
        self.bucket = bucket
        self.cpu = cpu
        self.memory = memory
    }
}
