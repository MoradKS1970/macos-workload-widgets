import Foundation

/// One measurement from the root collector daemon. Rates (CPU, disk, network) cover `interval` seconds
/// ending at `timestamp`. The daemon does not classify anything: it reports raw numbers per process,
/// and the menu bar app turns them into per-user buckets (see `Aggregator`).
public struct RawSample: Codable, Sendable, Equatable {
    public var timestamp: Date
    /// Seconds covered by the rate values.
    public var interval: Double
    public var bootTime: Date?
    public var cpu: CPUStats
    public var memory: MemoryStats
    public var disk: DiskStats
    public var network: NetworkStats
    /// 1, 5 and 15 minute load averages.
    public var loadAverage: [Double]
    /// GPU "Device Utilization", 0...1. Nil if no accelerator reported it.
    public var gpuUtilization: Double?
    public var thermalState: ThermalLevel
    /// Combined CPU + GPU + ANE power in watts from `powermetrics`. Nil until the first reading.
    public var powerWatts: Double?
    public var processes: [ProcessStats]
    public var collectorVersion: String

    public init(timestamp: Date, interval: Double, bootTime: Date?, cpu: CPUStats, memory: MemoryStats,
                disk: DiskStats, network: NetworkStats, loadAverage: [Double], gpuUtilization: Double?,
                thermalState: ThermalLevel, powerWatts: Double?, processes: [ProcessStats], collectorVersion: String) {
        self.timestamp = timestamp
        self.interval = interval
        self.bootTime = bootTime
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.network = network
        self.loadAverage = loadAverage
        self.gpuUtilization = gpuUtilization
        self.thermalState = thermalState
        self.powerWatts = powerWatts
        self.processes = processes
        self.collectorVersion = collectorVersion
    }
}

public struct CPUStats: Codable, Sendable, Equatable {
    /// Whole machine busy fraction, 0...1, from per-core tick counters.
    public var total: Double
    /// Busy fraction of the performance cores, if the machine has core types.
    public var performance: Double?
    /// Busy fraction of the efficiency cores, if the machine has core types.
    public var efficiency: Double?
    public var logicalCores: Int

    public init(total: Double, performance: Double?, efficiency: Double?, logicalCores: Int) {
        self.total = total
        self.performance = performance
        self.efficiency = efficiency
        self.logicalCores = logicalCores
    }
}

public struct MemoryStats: Codable, Sendable, Equatable {
    public var total: UInt64
    /// App memory + wired + compressed, the same definition Activity Monitor uses for "Memory Used".
    public var used: UInt64
    public var compressed: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure

    public init(total: UInt64, used: UInt64, compressed: UInt64, swapUsed: UInt64, pressure: MemoryPressure) {
        self.total = total
        self.used = used
        self.compressed = compressed
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public enum MemoryPressure: String, Codable, Sendable {
    case normal, warning, critical, unknown

    /// Maps the value of the `kern.memorystatus_vm_pressure_level` sysctl.
    public init(sysctlLevel: Int32) {
        switch sysctlLevel {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: self = .unknown
        }
    }
}

public struct DiskStats: Codable, Sendable, Equatable {
    /// Name of the data volume, e.g. "Macintosh HD".
    public var volumeName: String?
    public var readBytesPerSecond: Double
    public var writeBytesPerSecond: Double
    public var volumeTotal: UInt64
    public var volumeFree: UInt64
    /// Free space including purgeable files (what macOS offers for "important" writes).
    public var volumeAvailableForImportantUsage: UInt64?

    public init(volumeName: String? = nil, readBytesPerSecond: Double, writeBytesPerSecond: Double, volumeTotal: UInt64,
                volumeFree: UInt64, volumeAvailableForImportantUsage: UInt64?) {
        self.volumeName = volumeName
        self.readBytesPerSecond = readBytesPerSecond
        self.writeBytesPerSecond = writeBytesPerSecond
        self.volumeTotal = volumeTotal
        self.volumeFree = volumeFree
        self.volumeAvailableForImportantUsage = volumeAvailableForImportantUsage
    }
}

public struct NetworkStats: Codable, Sendable, Equatable {
    public var receivedBytesPerSecond: Double
    public var sentBytesPerSecond: Double

    public init(receivedBytesPerSecond: Double, sentBytesPerSecond: Double) {
        self.receivedBytesPerSecond = receivedBytesPerSecond
        self.sentBytesPerSecond = sentBytesPerSecond
    }
}

public enum ThermalLevel: String, Codable, Sendable {
    case nominal, fair, serious, critical, unknown
}

public struct ProcessStats: Codable, Sendable, Equatable {
    public var pid: Int32
    public var ppid: Int32
    public var uid: UInt32
    /// Executable name, e.g. "node" or "com.apple.Virtualization.VirtualMachine".
    public var name: String
    /// For interpreters (node, python, ...): the script or package being run, e.g. "claude".
    public var detail: String?
    /// CPU used over the sample interval, in cores (1.0 = one full core).
    public var cpu: Double
    /// Physical footprint in bytes (what Activity Monitor calls "Memory").
    public var memory: UInt64
    public var diskReadBytesPerSecond: Double
    public var diskWriteBytesPerSecond: Double
    public var threads: Int32
    public var startTime: Date?

    public init(pid: Int32, ppid: Int32, uid: UInt32, name: String, detail: String? = nil, cpu: Double, memory: UInt64,
                diskReadBytesPerSecond: Double = 0, diskWriteBytesPerSecond: Double = 0, threads: Int32 = 1,
                startTime: Date? = nil) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.name = name
        self.detail = detail
        self.cpu = cpu
        self.memory = memory
        self.diskReadBytesPerSecond = diskReadBytesPerSecond
        self.diskWriteBytesPerSecond = diskWriteBytesPerSecond
        self.threads = threads
        self.startTime = startTime
    }

    /// "node · claude" for interpreters, otherwise the executable name.
    public var displayName: String {
        if let detail, !detail.isEmpty { return "\(name) · \(detail)" }
        return name
    }
}
