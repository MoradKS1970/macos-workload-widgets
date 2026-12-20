import XCTest
@testable import WorkloadKit

final class UserTests: XCTestCase {
    func procs(_ list: [(UInt32, String)]) -> [ProcessStats] {
        list.enumerated().map { i, e in ProcessStats(pid: Int32(i + 10), ppid: 1, uid: e.0, name: e.1, cpu: 0, memory: 0) }
    }

    func testGroups() {
        let c = UserClassifier(consoleUID: 501, harnessUIDs: [502], nameForUID: { "u\($0)" })
        let g = c.groups(for: procs([(501, "a"), (502, "b"), (504, "c"), (503, "d"), (0, "e"), (4_294_967_294, "f")]))
        XCTAssertEqual(g[501]?.kind, .console)
        XCTAssertEqual(g[502]?.kind, .harness)
        XCTAssertEqual(g[503]?.kind, .other)
        XCTAssertEqual(g[503]?.colorSlot, 0)
        XCTAssertEqual(g[504]?.colorSlot, 1)
        XCTAssertEqual(g[504]?.name, "u504")
        XCTAssertNil(g[0])
        XCTAssertNil(g[4_294_967_294])
    }

    func testHarnessDetection() {
        let p = procs([(501, "claude"), (502, "claude"), (503, "Safari"), (0, "claude")])
        XCTAssertEqual(UserClassifier.detectHarnessUIDs(p, consoleUID: 501, rules: .default), [502])
        let idle = procs([(501, "Finder"), (504, "zsh"), (503, "Safari")])
        XCTAssertEqual(UserClassifier.detectHarnessUIDs(idle, consoleUID: 501, rules: .default,
                                                        accountName: { $0 == 504 ? "harness" : "guest" }), [504])
        XCTAssertTrue(UserClassifier.looksLikeHarness("ci-runner"))
        XCTAssertFalse(UserClassifier.looksLikeHarness("alex"))
        XCTAssertFalse(UserClassifier.looksLikeHarness("Administrator"))
    }

    func testScaling() {
        let v = UserValues(["a": 1, "b": 3]).scaled(toSum: 0.4)
        XCTAssertEqual(v["a"], 0.1, accuracy: 1e-9)
        XCTAssertEqual(v["b"], 0.3, accuracy: 1e-9)
        XCTAssertEqual(v["missing"], 0)
        XCTAssertEqual(UserValues.zero.scaled(toSum: 1), .zero)
        XCTAssertEqual(UserValues(["a": 1, "b": 3]).idsByValue(), ["b", "a"])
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

    let aggregator = Aggregator(classifier: UserClassifier(consoleUID: 501, harnessUIDs: [502]))

    func testCPUSplitAddsUpToTickTotal() {
        let s = sample([
            ProcessStats(pid: 10, ppid: 1, uid: 501, name: "Xcode", cpu: 1.0, memory: 1000),
            ProcessStats(pid: 11, ppid: 1, uid: 502, name: "swift-frontend", cpu: 3.0, memory: 2000),
            ProcessStats(pid: 12, ppid: 1, uid: 0, name: "kernel_task", cpu: 1.0, memory: 500),
        ], cpuTotal: 0.5)
        let split = aggregator.cpuByUser(s, groups: aggregator.groups(s))
        XCTAssertEqual(split.sum, 0.5, accuracy: 1e-9)
        XCTAssertEqual(split["uid:502"], 0.3, accuracy: 1e-9)
        XCTAssertEqual(split["uid:501"], 0.1, accuracy: 1e-9)
        XCTAssertEqual(split[UserGroup.systemID], 0.1, accuracy: 1e-9)
    }

    func testMemoryNeverExceedsUsed() {
        let s = sample([
            ProcessStats(pid: 10, ppid: 1, uid: 501, name: "a", cpu: 0, memory: 8_000),
            ProcessStats(pid: 11, ppid: 1, uid: 502, name: "b", cpu: 0, memory: 8_000),
        ], used: 10_000)
        XCTAssertEqual(aggregator.memoryByUser(s, groups: aggregator.groups(s)).sum, 10_000, accuracy: 1e-6)
    }

    func testHarnessCountersCountProcessTreesOnce() {
        let start = Date(timeIntervalSince1970: 999_000)
        let s = sample([
            ProcessStats(pid: 20, ppid: 1, uid: 502, name: "claude", cpu: 0.1, memory: 1),
            ProcessStats(pid: 21, ppid: 20, uid: 502, name: "claude", cpu: 0.1, memory: 1),  // child, not a new session
            ProcessStats(pid: 22, ppid: 1, uid: 502, name: "node", detail: "claude", cpu: 0.1, memory: 1),
            ProcessStats(pid: 23, ppid: 1, uid: 501, name: "claude", cpu: 0.1, memory: 1),   // the console user's own, not harness
            ProcessStats(pid: 24, ppid: 1, uid: 503, name: "claude", cpu: 0.1, memory: 1),   // guest, not harness
            ProcessStats(pid: 30, ppid: 20, uid: 502, name: "xcodebuild", cpu: 0.1, memory: 1, startTime: start),
            ProcessStats(pid: 31, ppid: 30, uid: 502, name: "swift-build", cpu: 0.1, memory: 1),
            ProcessStats(pid: 32, ppid: 20, uid: 502, name: "cargo", cpu: 0.1, memory: 1, startTime: start.addingTimeInterval(60)),
            ProcessStats(pid: 40, ppid: 1, uid: 501, name: "com.apple.Virtualization.VirtualMachine", cpu: 0.4, memory: 1),
            ProcessStats(pid: 41, ppid: 1, uid: 502, name: "qemu-system-aarch64", cpu: 0.4, memory: 1),
        ])
        let snap = aggregator.summarize(s, groups: aggregator.groups(s), history: [], hostName: "Mac")
        let act = snap.activity
        XCTAssertEqual(act.agentSessions, 2)
        XCTAssertEqual(act.buildsRunning, 2)
        XCTAssertEqual(act.oldestBuildStart, start)
        XCTAssertEqual(act.containerVMs, 2)
        XCTAssertEqual(act.topProcesses.first?.name, "Virtualization VM")
        XCTAssertEqual(act.topProcesses.first?.userID, "uid:501")
        XCTAssertEqual(act.processCount, 10)
        XCTAssertEqual(snap.users.map(\.kind), [.harness, .console, .other, .system])
    }

    func testUsersFromHistoryKeepTheirGroup() {
        let guest = UserGroup(id: "uid:503", uid: 503, name: "Guest", kind: .other)
        let bin = HistoryBin(start: Date(timeIntervalSince1970: 999_990), cpuByUser: UserValues(["uid:503": 0.2]))
        let s = sample([ProcessStats(pid: 10, ppid: 1, uid: 501, name: "a", cpu: 0.1, memory: 1)])
        let snap = aggregator.summarize(s, groups: aggregator.groups(s), history: [bin],
                                        knownUsers: [guest.id: guest], hostName: "Mac")
        XCTAssertEqual(snap.user("uid:503")?.name, "Guest")
        XCTAssertFalse(snap.activeUsers.contains(guest))
    }

    func testPurgeable() {
        let s = sample([])
        let snap = aggregator.summarize(s, groups: aggregator.groups(s), history: [], hostName: "Mac")
        XCTAssertEqual(snap.disk.purgeable, 10)
        XCTAssertEqual(snap.cpu.byUser[UserGroup.systemID], 0.5, accuracy: 1e-9) // no processes: all system
    }

    func testPatternWildcard() {
        let p = ProcessStats(pid: 1, ppid: 0, uid: 0, name: "qemu-system-x86_64", cpu: 0, memory: 0)
        XCTAssertTrue(HarnessRules.matches(p, ["QEMU-system*"]))
        XCTAssertFalse(HarnessRules.matches(p, ["qemu"]))
        XCTAssertEqual(HarnessRules.parseList(" a, b\nc ,, "), ["a", "b", "c"])
    }
}

final class CPUHistoryTests: XCTestCase {
    func point(_ cpu: [String: Double], net: Double = 0) -> HistoryBin {
        HistoryBin(start: .distantPast, cpuByUser: UserValues(cpu), receivedBytesPerSecond: net)
    }

    func testAveragingAndWindow() {
        var h = CPUHistory(binSeconds: 30, binCount: 30)
        let t0 = Date(timeIntervalSinceReferenceDate: 30 * 1000)
        h.add(point(["a": 0.2], net: 100), at: t0)
        h.add(point(["a": 0.4, "b": 0.2], net: 300), at: t0.addingTimeInterval(2))
        XCTAssertEqual(h.bins.count, 1)
        XCTAssertEqual(h.bins[0].cpuByUser["a"], 0.3, accuracy: 1e-9)
        XCTAssertEqual(h.bins[0].cpuByUser["b"], 0.1, accuracy: 1e-9)
        XCTAssertEqual(h.bins[0].receivedBytesPerSecond, 200, accuracy: 1e-9)
        XCTAssertEqual(h.bins[0].start, t0)

        h.add(point(["h": 1]), at: t0.addingTimeInterval(65)) // two bins later, one gap
        let w = h.window(endingAt: t0.addingTimeInterval(65))
        XCTAssertEqual(w.count, 30)
        XCTAssertEqual(w[29]?.cpuByUser["h"], 1)
        XCTAssertNil(w[28])
        XCTAssertEqual(w[27]?.cpuByUser["a"] ?? 0, 0.3, accuracy: 1e-9)
        XCTAssertEqual(h.userIDs, ["a", "b", "h"])
    }

    func testPrunesOldBins() {
        var h = CPUHistory(binSeconds: 30, binCount: 30)
        let t0 = Date(timeIntervalSinceReferenceDate: 30 * 1000)
        h.add(point(["a": 1]), at: t0)
        h.add(point(["a": 1]), at: t0.addingTimeInterval(30 * 30))
        XCTAssertEqual(h.bins.count, 1)
    }

    func testCodableRoundTrip() throws {
        var h = CPUHistory()
        h.add(point(["a": 0.5]), at: Date())
        let data = try JSONEncoder().encode(h)
        XCTAssertEqual(try JSONDecoder().decode(CPUHistory.self, from: data), h)
    }
}

final class FormatTests: XCTestCase {
    func testFormats() {
        XCTAssertEqual(Format.percent(0.724), "72%")
        XCTAssertEqual(Format.processCPU(2.12), "212%")
        XCTAssertEqual(Format.memory(23.4 * 1_073_741_824), "23.4 GB")
        XCTAssertEqual(Format.memory(Double(512 * 1_048_576)), "512 MB")
        XCTAssertEqual(Format.memoryGB(UInt64(19.4 * 1_073_741_824)), "19.4")
        XCTAssertEqual(Format.memoryTotal(34_359_738_368), "32 GB")
        XCTAssertEqual(Format.diskSize(1_000_000_000_000), "1 TB")
        XCTAssertEqual(Format.diskSize(412_000_000_000), "412 GB")
        XCTAssertEqual(Format.rateNumber(48.2e6), "48.2")
        XCTAssertEqual(Format.rateNumber(84e6), "84")
        XCTAssertEqual(Format.rate(3_000), "3 KB/s")
        XCTAssertEqual(Format.duration(12 * 86_400 + 4 * 3_600 + 59), "12d 4h")
        XCTAssertEqual(Format.duration(5 * 60), "5m")
        XCTAssertEqual(Format.count(4_812), "4,812")
        XCTAssertEqual(Format.watts(21.4), "21 W")
        XCTAssertEqual(Format.watts(0.38), "0.4 W")
    }

    func testSnapshotRoundTrip() throws {
        let snap = SampleData.snapshot(at: Date(timeIntervalSince1970: 1_800_000_000), withGuest: true)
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
