import Foundation

/// Runs `/usr/bin/powermetrics` (root only, ships with macOS) at a slow cadence and keeps the latest
/// combined CPU + GPU + ANE power. powermetrics has its own cost, hence 10 s between readings.
/// With `-f plist` it writes one property list per sample, separated by NUL bytes.
final class PowerMetricsReader {
    static let intervalMilliseconds = 10_000

    private let lock = NSLock()
    private var process: Process?
    private var buffer = Data()
    private var watts: Double?
    private var failed = false

    var latestWatts: Double? {
        lock.lock(); defer { lock.unlock() }
        return watts
    }

    func startIfNeeded() {
        lock.lock(); defer { lock.unlock() }
        guard process == nil, !failed, getuid() == 0,
              FileManager.default.isExecutableFile(atPath: "/usr/bin/powermetrics") else { return }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
        p.arguments = ["--samplers", "cpu_power,gpu_power,ane_power", "-i", "\(Self.intervalMilliseconds)", "-f", "plist"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.consume(chunk)
        }
        p.terminationHandler = { [weak self] proc in
            guard let self else { return }
            self.lock.lock()
            self.process = nil
            // If it dies straight away (sampler names changed in a new macOS), don't keep restarting it.
            if proc.terminationStatus != 0 && proc.terminationStatus != SIGTERM { self.failed = true }
            self.lock.unlock()
        }
        do {
            try p.run()
            process = p
        } catch {
            failed = true
        }
    }

    func stop() {
        lock.lock(); let p = process; process = nil; lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    private func consume(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        buffer.append(chunk)
        while let end = buffer.firstIndex(of: 0) {
            let document = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            if let w = Self.parseWatts(Data(document)) { watts = w }
        }
        if buffer.count > 4_000_000 { buffer.removeAll() } // never let a bad stream grow without bound
    }

    /// Reads processor.combined_power (mW), or the sum of cpu/gpu/ane power on older releases.
    static func parseWatts(_ data: Data) -> Double? {
        guard !data.isEmpty,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let processor = plist["processor"] as? [String: Any] else { return nil }
        func mw(_ key: String) -> Double? { (processor[key] as? NSNumber)?.doubleValue }
        if let combined = mw("combined_power") { return combined / 1000 }
        let parts = ["cpu_power", "gpu_power", "ane_power"].compactMap(mw)
        return parts.isEmpty ? nil : parts.reduce(0, +) / 1000
    }
}
