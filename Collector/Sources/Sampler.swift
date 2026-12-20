import Foundation
import WorkloadKit

/// Takes samples on demand. Rates are computed from the previous sample, so the first request after
/// a pause takes a short baseline first. Requests closer together than `minimumInterval` get the
/// cached result, so several clients never make the daemon sample faster than once a second.
final class Sampler {
    static let minimumInterval: TimeInterval = 1.0
    /// A previous sample older than this is too stale to compute rates from.
    static let maximumInterval: TimeInterval = 10.0
    static let baselineDelay: TimeInterval = 0.5

    private let queue = DispatchQueue(label: "collector.sampler")
    private let cpu = CPUSampler()
    private let memory = MemorySampler()
    private let disk = DiskSampler()
    private let network = NetworkSampler()
    private let processes = ProcessSampler()
    private let gpu = GPUSampler()
    private let power = PowerMetricsReader()

    private var lastSampleTime: Date?
    private var cached: Data?

    func latest(_ completion: @escaping (Result<Data, Error>) -> Void) {
        queue.async { [self] in
            power.startIfNeeded()
            let now = Date()
            if let last = lastSampleTime, let cached, now.timeIntervalSince(last) < Self.minimumInterval {
                completion(.success(cached))
                return
            }
            if lastSampleTime.map({ now.timeIntervalSince($0) > Self.maximumInterval }) ?? true {
                _ = takeSample() // baseline for the rate counters
                Thread.sleep(forTimeInterval: Self.baselineDelay)
            }
            guard let sample = takeSample() else {
                completion(.failure(SamplerError.noBaseline))
                return
            }
            do {
                let data = try RawSampleCoding.encoder.encode(sample)
                cached = data
                completion(.success(data))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Reads every source. Returns nil for the very first call (no previous values for the rates).
    private func takeSample() -> RawSample? {
        let now = Date()
        let interval = lastSampleTime.map { now.timeIntervalSince($0) }
        lastSampleTime = now

        let cpuStats = cpu.sample()
        let procs = processes.sample()
        let diskRates = disk.sample()
        let netRates = network.sample()
        guard let interval, interval > 0, let cpuStats else { return nil }

        return RawSample(
            timestamp: now,
            interval: interval,
            bootTime: SystemInfo.bootTime(),
            cpu: cpuStats,
            memory: memory.sample(),
            disk: DiskStats(volumeName: DiskSampler.volumeName, readBytesPerSecond: diskRates?.read ?? 0, writeBytesPerSecond: diskRates?.write ?? 0,
                            volumeTotal: DiskSampler.volumeTotal, volumeFree: DiskSampler.volumeFree(),
                            volumeAvailableForImportantUsage: DiskSampler.volumeAvailableForImportantUsage()),
            network: NetworkStats(receivedBytesPerSecond: netRates?.received ?? 0, sentBytesPerSecond: netRates?.sent ?? 0),
            loadAverage: SystemInfo.loadAverage(),
            gpuUtilization: gpu.utilization(),
            thermalState: SystemInfo.thermalState(),
            powerWatts: power.latestWatts,
            processes: procs,
            collectorVersion: WorkloadConstants.collectorVersion
        )
    }

    func shutdown() {
        power.stop()
    }

    enum SamplerError: Error, CustomStringConvertible {
        case noBaseline
        var description: String { "collector has no baseline sample yet" }
    }
}

/// Turns ever-increasing counters into per-second rates.
struct RateCounter {
    private var last: (value: UInt64, time: Date)?

    mutating func rate(_ value: UInt64, at time: Date = Date()) -> Double? {
        defer { last = (value, time) }
        guard let last, value >= last.value else { return nil }
        let dt = time.timeIntervalSince(last.time)
        guard dt > 0 else { return nil }
        return Double(value - last.value) / dt
    }
}
