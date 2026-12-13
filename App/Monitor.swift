import Foundation
import SystemConfiguration
import WidgetKit
import WorkloadKit

/// Polls the collector every 2 s, keeps the CPU history, and feeds the widgets through the App Group.
@MainActor
final class Monitor: ObservableObject {
    static let sampleInterval: TimeInterval = 2
    /// How often the snapshot file is rewritten, and how often WidgetKit is asked to reload.
    /// WidgetKit rate-limits reloads, so the widgets may refresh less often than this; the CPU history
    /// in the snapshot keeps their chart continuous either way.
    static let writeInterval: TimeInterval = 10
    static let reloadInterval: TimeInterval = 60

    @Published private(set) var snapshot: WidgetSnapshot?
    @Published private(set) var lastError: String?
    @Published private(set) var collectorState: String = DaemonManager.statusText
    @Published var rules: HarnessRules {
        didSet { saveRules() }
    }

    let storeAvailable: Bool
    private let store: SnapshotStore?
    private let client = CollectorClient()
    private var history = CPUHistory()
    private var timer: Timer?
    private var inFlight = false
    private var lastWrite = Date.distantPast
    private var lastReload = Date.distantPast
    private let labels = BucketLabels(user: Monitor.consoleUserLabel())
    private let hostName = Monitor.computerName()

    private static let rulesKey = "harnessRules"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.rulesKey),
           let saved = try? JSONDecoder().decode(HarnessRules.self, from: data) {
            rules = saved
        } else {
            rules = .default
        }
        store = SnapshotStore.appGroup()
        storeAvailable = store != nil
        if let previous = store?.read() {
            // Keep the chart across app restarts; bins outside the 15-minute window are dropped.
            history = CPUHistory(bins: previous.cpuHistory)
            history.prune(now: Date())
            snapshot = previous
        }
        start()
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.sampleInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer?.tolerance = 0.3
        tick()
    }

    func tick() {
        guard !inFlight else { return }
        inFlight = true
        client.fetch { [weak self] result in
            Task { @MainActor in self?.handle(result) }
        }
    }

    private func handle(_ result: Result<RawSample, Error>) {
        inFlight = false
        collectorState = DaemonManager.statusText
        switch result {
        case .failure(let error):
            lastError = error.localizedDescription
        case .success(let sample):
            lastError = nil
            let aggregator = Aggregator(classifier: BucketClassifier(consoleUID: getuid()), rules: rules)
            history.add(aggregator.cpuByBucket(sample), at: sample.timestamp)
            let snap = aggregator.summarize(sample, history: history.bins, hostName: hostName, labels: labels)
            snapshot = snap
            publish(snap, at: sample.timestamp)
        }
    }

    private func publish(_ snap: WidgetSnapshot, at now: Date) {
        guard let store else { return }
        if now.timeIntervalSince(lastWrite) >= Self.writeInterval {
            do {
                try store.write(snap)
                lastWrite = now
            } catch {
                lastError = "Could not write the widget snapshot: \(error.localizedDescription)"
            }
        }
        if now.timeIntervalSince(lastReload) >= Self.reloadInterval {
            WidgetCenter.shared.reloadAllTimelines()
            lastReload = now
        }
    }

    /// Writes the current snapshot and reloads the widgets right away (menu item "Refresh widgets").
    func refreshWidgetsNow() {
        lastWrite = .distantPast
        lastReload = .distantPast
        if let snapshot { publish(snapshot, at: Date()) }
    }

    private func saveRules() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: Self.rulesKey)
        }
    }

    /// First name of the signed-in user ("Morad"), used as the label of the blue bucket.
    nonisolated static func consoleUserLabel() -> String {
        let full = NSFullUserName()
        let first = full.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? NSUserName() : first
    }

    nonisolated static func computerName() -> String {
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty { return name }
        return "Mac"
    }
}
