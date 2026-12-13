import XCTest
@testable import WorkloadKit

final class BucketTests: XCTestCase {
    func testClassification() {
        let c = BucketClassifier(consoleUID: 501)
        XCTAssertEqual(c.bucket(for: 501), .user)
        XCTAssertEqual(c.bucket(for: 502), .harness)
        XCTAssertEqual(c.bucket(for: 0), .system)
        XCTAssertEqual(c.bucket(for: 88), .system)           // _windowserver
        XCTAssertEqual(c.bucket(for: 4_294_967_294), .system) // nobody
    }

    func testScaling() {
        let v = BucketValues(user: 1, harness: 3, system: 0).scaled(toSum: 0.4)
        XCTAssertEqual(v.user, 0.1, accuracy: 1e-9)
        XCTAssertEqual(v.harness, 0.3, accuracy: 1e-9)
        XCTAssertEqual(BucketValues.zero.scaled(toSum: 1), .zero)
    }
}

final class AggregatorTests: XCTestCase {
    func sample(_ processes: [ProcessStats], cpuTotal: Double = 0.5, cores: Int = 10, used: UInt64 = 10_000) -> RawSample {
        RawSample(timestamp: Date(timeIntervalSince1970: 1_000_000), interval: 2, bootTime: nil,
                  cpu: CPUStats(total: cpuTotal, performance: 0.6, efficiency: 0.3, logicalCores: cores),
                  memory: MemoryStats(total: 20_000, used: used, compressed: 0, swapUsed: 0, pressure: .normal),
                  disk: DiskStats(readBytesPerSecond: 0, writeBytesPerSecond: 0, volumeTotal: 100, volumeFree: 40,
                                  volumeAvailableForImportantUsage: 50),
                  network: NetworkStats(receivedBytesPerSecond: 0, sentBytesPerSecond: 0),
                  loadAverage: [1, 2, 3], gpuUtilization: nil, thermalState: .nominal, powerWatts: nil,
                  processes: processes, collectorVersion: "test")
    }

    func testCPUSplitAddsUpToTickTotal() {
        let s = sample([
            ProcessStats(pid: 10, ppid: 1, uid: 501, name: "Xcode", cpu: 1.0, memory: 1000),
            ProcessStats(pid: 11, ppid: 1, uid: 502, name: "swift-frontend", cpu: 3.0, memory: 2000),
            ProcessStats(pid: 12, ppid: 1, uid: 0, name: "kernel_task", cpu: 1.0, memory: 500),
        ], cpuTotal: 0.5)
        let a = Aggregator(classifier: BucketClassifier(consoleUID: 501))
        let split = a.cpuByBucket(s)
        XCTAssertEqual(split.sum, 0.5, accuracy: 1e-9)
        XCTAssertEqual(split.harness, 0.3, accuracy: 1e-9)
        XCTAssertEqual(split.user, 0.1, accuracy: 1e-9)
    }

    func testMemoryNeverExceedsUsed() {
        let s = sample([
            ProcessStats(pid: 10, ppid: 1, uid: 501, name: "a", cpu: 0, memory: 8_000),
            ProcessStats(pid: 11, ppid: 1, uid: 502, name: "b", cpu: 0, memory: 8_000),
        ], used: 10_000)
        let m = Aggregator(classifier: BucketClassifier(consoleUID: 501)).memoryByBucket(s)
        XCTAssertEqual(m.sum, 10_000, accuracy: 1e-6)
    }

    func testHarnessCountersCountProcessTreesOnce() {
        let start = Date(timeIntervalSince1970: 999_000)
        let s = sample([
            ProcessStats(pid: 20, ppid: 1, uid: 502, name: "claude", cpu: 0.1, memory: 1),
            ProcessStats(pid: 21, ppid: 20, uid: 502, name: "claude", cpu: 0.1, memory: 1),  // child, not a new session
            ProcessStats(pid: 22, ppid: 1, uid: 502, name: "node", detail: "claude", cpu: 0.1, memory: 1),
            ProcessStats(pid: 23, ppid: 1, uid: 501, name: "claude", cpu: 0.1, memory: 1),   // Morad's own, not harness
            ProcessStats(pid: 30, ppid: 20, uid: 502, name: "xcodebuild", cpu: 0.1, memory: 1, startTime: start),
            ProcessStats(pid: 31, ppid: 30, uid: 502, name: "swift-build", cpu: 0.1, memory: 1),
            ProcessStats(pid: 32, ppid: 20, uid: 502, name: "cargo", cpu: 0.1, memory: 1, startTime: start.addingTimeInterval(60)),
            ProcessStats(pid: 40, ppid: 1, uid: 501, name: "com.apple.Virtualization.VirtualMachine", cpu: 0.4, memory: 1),
            ProcessStats(pid: 41, ppid: 1, uid: 502, name: "qemu-system-aarch64", cpu: 0.4, memory: 1),
        ])
        let act = Aggregator(classifier: BucketClassifier(consoleUID: 501)).summarize(
            s, history: [], hostName: "Mac", labels: BucketLabels(user: "Morad")).activity
        XCTAssertEqual(act.agentSessions, 2)
        XCTAssertEqual(act.buildsRunning, 2)
        XCTAssertEqual(act.oldestBuildStart, start)
        XCTAssertEqual(act.containerVMs, 2)
        XCTAssertEqual(act.topProcesses.first?.name, "Virtualization VM")
        XCTAssertEqual(act.processCount, 9)
    }

    func testPurgeable() {
        let snap = Aggregator(classifier: BucketClassifier(consoleUID: 501)).summarize(
            sample([]), history: [], hostName: "Mac", labels: BucketLabels(user: "Morad"))
        XCTAssertEqual(snap.disk.purgeable, 10)
        XCTAssertEqual(snap.cpu.byBucket.system, 0.5, accuracy: 1e-9) // no processes: all system
    }

    func testPatternWildcard() {
        let p = ProcessStats(pid: 1, ppid: 0, uid: 0, name: "qemu-system-x86_64", cpu: 0, memory: 0)
        XCTAssertTrue(HarnessRules.matches(p, ["QEMU-system*"]))
        XCTAssertFalse(HarnessRules.matches(p, ["qemu"]))
        XCTAssertEqual(HarnessRules.parseList(" a, b\nc ,, "), ["a", "b", "c"])
    }
}

final class CPUHistoryTests: XCTestCase {
    func testAveragingAndWindow() {
        var h = CPUHistory(binSeconds: 30, binCount: 30)
        let t0 = Date(timeIntervalSinceReferenceDate: 30 * 1000)
        h.add(BucketValues(user: 0.2), at: t0)
        h.add(BucketValues(user: 0.4), at: t0.addingTimeInterval(2))
        XCTAssertEqual(h.bins.count, 1)
        XCTAssertEqual(h.bins[0].byBucket.user, 0.3, accuracy: 1e-9)

        h.add(BucketValues(harness: 1), at: t0.addingTimeInterval(65)) // two bins later, one gap
        let w = h.window(endingAt: t0.addingTimeInterval(65))
        XCTAssertEqual(w.count, 30)
        XCTAssertEqual(w[29]?.byBucket.harness, 1)
        XCTAssertNil(w[28])
        XCTAssertEqual(w[27]?.byBucket.user ?? 0, 0.3, accuracy: 1e-9)
    }

    func testPrunesOldBins() {
        var h = CPUHistory(binSeconds: 30, binCount: 30)
        let t0 = Date(timeIntervalSinceReferenceDate: 30 * 1000)
        h.add(BucketValues(user: 1), at: t0)
        h.add(BucketValues(user: 1), at: t0.addingTimeInterval(30 * 30))
        XCTAssertEqual(h.bins.count, 1)
    }

    func testCodableRoundTrip() throws {
        var h = CPUHistory()
        h.add(BucketValues(user: 0.5), at: Date())
        let data = try JSONEncoder().encode(h)
        XCTAssertEqual(try JSONDecoder().decode(CPUHistory.self, from: data), h)
    }
}

final class FormatTests: XCTestCase {
    func testFormats() {
        XCTAssertEqual(Format.percent(0.724), "72%")
        XCTAssertEqual(Format.processCPU(2.12), "212%")
        XCTAssertEqual(Format.memory(23.4 * 1_073_741_824), "23.4 GB")
        XCTAssertEqual(Format.memoryTotal(34_359_738_368), "32 GB")
        XCTAssertEqual(Format.diskSize(1_000_000_000_000), "1 TB")
        XCTAssertEqual(Format.diskSize(412_000_000_000), "412 GB")
        XCTAssertEqual(Format.rateNumber(48.2e6), "48.2")
        XCTAssertEqual(Format.rateNumber(84e6), "84")
        XCTAssertEqual(Format.rate(3_000), "3 KB/s")
        XCTAssertEqual(Format.duration(12 * 86_400 + 4 * 3_600 + 59), "12d 4h")
        XCTAssertEqual(Format.duration(5 * 60), "5m")
        XCTAssertEqual(Format.count(4_812), "4,812")
    }

    func testSnapshotRoundTrip() throws {
        let snap = SampleData.snapshot(at: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try SnapshotStore.encoder.encode(snap)
        let back = try SnapshotStore.decoder.decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(back, snap)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("snapshot.json")
        let store = SnapshotStore(fileURL: url)
        try store.write(snap)
        XCTAssertEqual(store.read(), snap)
    }
}
