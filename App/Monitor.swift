import Foundation
import SystemConfiguration
import WidgetKit
import WorkloadKit

/// Polls the collector every 2 s, keeps the history, and feeds the widgets through the App Group.
@MainActor
final class Monitor: ObservableObject {
    static let sampleInterval: TimeInterval = 2
    /// How often the snapshot file is rewritten, and how often WidgetKit is asked to reload.
    /// WidgetKit rate-limits reloads, so the widgets may refresh less often than this; the history
    /// in the snapshot keeps their charts continuous either way.
    static let writeInterval: TimeInterval = 10
    static let reloadInterval: TimeInterval = 60

    @Published private(set) var snapshot: WidgetSnapshot?
    @Published private(set) var lastError: String?
    @Published private(set) var collectorState: String = DaemonManager.statusText
    @Published var rules: HarnessRules {
        didSet { saveRules() }
    }
    /// Short name of the harness account picked in Settings; empty = detect automatically.
    @Published var harnessUserName: String {
        didSet { UserDefaults.standard.set(harnessUserName, forKey: Self.harnessUserKey) }
    }
    /// Harness accounts found automatically (a login account other than yours running an agent).
    @Published private(set) var detectedHarnessUIDs: Set<UInt32>

    let storeAvailable: Bool
    private let store: SnapshotStore?
    private let client = CollectorClient()
    private var history = CPUHistory()
    /// Every user group seen, so users that only remain in the history keep their name and colour.
    private var knownUsers: [String: UserGroup] = [:]
    private var timer: Timer?
    private var inFlight = false
    private var lastWrite = Date.distantPast
    private var lastReload = Date.distantPast
    private let hostName = Monitor.computerName()

    private static let rulesKey = "harnessRules"
    private static let harnessUserKey = "harnessUserName"
    private static let detectedHarnessKey = "detectedHarnessUIDs"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.rulesKey),
           let saved = try? JSONDecoder().decode(HarnessRules.self, from: data) {
            rules = saved
        } else {
            rules = .default
        }
        harnessUserName = defaults.string(forKey: Self.harnessUserKey) ?? ""
        detectedHarnessUIDs = Set((defaults.array(forKey: Self.detectedHarnessKey) as? [Int] ?? []).map { UInt32($0) })
        store = SnapshotStore.appGroup()
        storeAvailable = store != nil
        if let previous = store?.read() {
            // Keep the charts across app restarts; bins outside the 15-minute window are dropped.
            history = CPUHistory(bins: previous.history)
            history.prune(now: Date())
            for user in previous.users { knownUsers[user.id] = user }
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

    /// The harness accounts in effect: the one picked in Settings, else the detected ones.
    var harnessUIDs: Set<UInt32> {
        if !harnessUserName.isEmpty, let pw = getpwnam(harnessUserName) { return [pw.pointee.pw_uid] }
        return detectedHarnessUIDs
    }

    private func handle(_ result: Result<RawSample, Error>) {
        inFlight = false
        collectorState = DaemonManager.statusText
        switch result {
        case .failure(let error):
            lastError = error.localizedDescription
        case .success(let sample):
            lastError = nil
            let console = getuid()
            if harnessUserName.isEmpty {
                let found = UserClassifier.detectHarnessUIDs(sample.processes, consoleUID: console, rules: rules,
                                                             accountName: { Monitor.accountName(for: $0) })
                if !found.isSubset(of: detectedHarnessUIDs) {
                    detectedHarnessUIDs.formUnion(found)
                    UserDefaults.standard.set(detectedHarnessUIDs.map { Int($0) }, forKey: Self.detectedHarnessKey)
                }
            }
            let classifier = UserClassifier(consoleUID: console, harnessUIDs: harnessUIDs,
                                            nameForUID: { Monitor.displayName(for: $0) })
            let aggregator = Aggregator(classifier: classifier, rules: rules)
            let groups = aggregator.groups(sample)
            for g in groups.values { knownUsers[g.id] = g }
            history.add(aggregator.historyPoint(sample, groups: groups), at: sample.timestamp)
            let snap = aggregator.summarize(sample, groups: groups, history: history.bins,
                                            knownUsers: knownUsers, hostName: hostName)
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

    /// Forget automatically detected harness accounts (Settings button).
    func resetDetectedHarness() {
        detectedHarnessUIDs = []
        UserDefaults.standard.removeObject(forKey: Self.detectedHarnessKey)
    }

    private func saveRules() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: Self.rulesKey)
        }
    }

    /// Display name for a login account: the first word of the full name ("Morad", "Guest"),
    /// or the short name. The harness is labelled "Harness" by the views.
    nonisolated static func displayName(for uid: UInt32) -> String {
        guard let pw = getpwuid(uid) else { return "uid \(uid)" }
        let short = String(cString: pw.pointee.pw_name)
        let gecos = pw.pointee.pw_gecos.map { String(cString: $0) } ?? ""
        let first = gecos.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? short : first
    }

    /// Short account name ("harness").
    nonisolated static func accountName(for uid: UInt32) -> String? {
        guard let pw = getpwuid(uid) else { return nil }
        return String(cString: pw.pointee.pw_name)
    }

    /// First name of the user running the app ("Morad").
    nonisolated static func consoleUserLabel() -> String {
        displayName(for: getuid())
    }

    /// Login accounts on this Mac (UID 501 and up), for the harness picker.
    nonisolated static func loginAccounts() -> [LoginAccount] {
        var result: [LoginAccount] = []
        setpwent()
        while let pw = getpwent() {
            let uid = pw.pointee.pw_uid
            guard UserClassifier.isHumanUID(uid), !result.contains(where: { $0.uid == uid }) else { continue }
            let name = String(cString: pw.pointee.pw_name)
            let full = pw.pointee.pw_gecos.map { String(cString: $0) } ?? name
            result.append(LoginAccount(name: name, fullName: full.isEmpty ? name : full, uid: uid))
        }
        endpwent()
        return result.sorted { $0.uid < $1.uid }
    }

    nonisolated static func computerName() -> String {
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty { return name }
        return "Mac"
    }
}

struct LoginAccount: Hashable {
    var name: String
    var fullName: String
    var uid: UInt32
}
