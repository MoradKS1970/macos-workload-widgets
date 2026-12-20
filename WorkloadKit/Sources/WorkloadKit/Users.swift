import Foundation

/// What kind of account a group of processes belongs to. Decides the colour family.
public enum UserKind: String, Codable, Sendable, CaseIterable {
    /// The person signed in at the console, i.e. the user running the menu bar app. Blue.
    case console
    /// The headless agent-harness account(s). Orange.
    case harness
    /// Any other login account, e.g. "guest". One colour each from a small palette.
    case other
    /// root, the `_`-prefixed service accounts, nobody and the kernel. Grey.
    case system
}

/// One user (or the System group) as shown in the widgets.
public struct UserGroup: Codable, Sendable, Hashable, Identifiable {
    /// "uid:501", or "system".
    public var id: String
    public var uid: UInt32?
    public var name: String
    public var kind: UserKind
    /// Index into the palette for `.other` users; 0 for the other kinds.
    public var colorSlot: Int

    public init(id: String, uid: UInt32?, name: String, kind: UserKind, colorSlot: Int = 0) {
        self.id = id
        self.uid = uid
        self.name = name
        self.kind = kind
        self.colorSlot = colorSlot
    }

    public static let systemID = "system"
    public static let system = UserGroup(id: systemID, uid: nil, name: "System", kind: .system)

    public static func id(for uid: UInt32) -> String { "uid:\(uid)" }

    /// Display order: harness, you, other users, system.
    public var sortRank: Int {
        switch kind {
        case .harness: return 0
        case .console: return 1
        case .other: return 2
        case .system: return 3
        }
    }

    public static func displayOrder(_ a: UserGroup, _ b: UserGroup) -> Bool {
        if a.sortRank != b.sortRank { return a.sortRank < b.sortRank }
        return (a.uid ?? 0) < (b.uid ?? 0)
    }
}

/// Maps a UID to a user group. Attribution is by the UID a process runs as, so a process the
/// harness starts through `sudo` or a root helper counts as System.
public struct UserClassifier: Sendable {
    public var consoleUID: UInt32
    /// Harness accounts, from Settings or remembered from `detectHarnessUIDs`.
    public var harnessUIDs: Set<UInt32>
    /// Resolves a UID to a display name (first name or short name).
    public var nameForUID: @Sendable (UInt32) -> String

    public init(consoleUID: UInt32, harnessUIDs: Set<UInt32> = [], nameForUID: @escaping @Sendable (UInt32) -> String = { "uid \($0)" }) {
        self.consoleUID = consoleUID
        self.harnessUIDs = harnessUIDs
        self.nameForUID = nameForUID
    }

    /// Human accounts on macOS start at 501. Very large values are `nobody` (-2) and similar.
    public static func isHumanUID(_ uid: UInt32) -> Bool {
        uid >= 501 && uid < 100_000
    }

    /// Login accounts other than the console user that run an agent process: the harness, when it
    /// is not picked in Settings. The app remembers what it finds, so the colour stays orange while
    /// no agent happens to run.
    public static func detectHarnessUIDs(_ processes: [ProcessStats], consoleUID: UInt32, rules: HarnessRules,
                                         accountName: (UInt32) -> String? = { _ in nil }) -> Set<UInt32> {
        var result = Set<UInt32>()
        var checked = Set<UInt32>()
        for p in processes where p.uid != consoleUID && isHumanUID(p.uid) {
            if HarnessRules.matches(p, rules.agentPatterns) { result.insert(p.uid) }
            if checked.insert(p.uid).inserted, let name = accountName(p.uid), looksLikeHarness(name) {
                result.insert(p.uid)
            }
        }
        return result
    }

    /// Account names that are clearly an agent or CI account: "harness", "claude", "agent", "ci", "_ci-runner", ...
    public static func looksLikeHarness(_ accountName: String) -> Bool {
        let words = accountName.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.contains { ["harness", "claude", "agent", "agents", "ci", "bot", "runner", "builder"].contains(String($0)) }
    }

    /// Group for every login account in the sample; everything else is `UserGroup.system`.
    public func groups(for processes: [ProcessStats]) -> [UInt32: UserGroup] {
        var humans = Set<UInt32>()
        for p in processes where Self.isHumanUID(p.uid) { humans.insert(p.uid) }
        let harness = harnessUIDs
        let others = humans.subtracting(harness).subtracting([consoleUID]).sorted()
        var map: [UInt32: UserGroup] = [:]
        for uid in humans {
            let kind: UserKind = uid == consoleUID ? .console : harness.contains(uid) ? .harness : .other
            let slot = kind == .other ? (others.firstIndex(of: uid) ?? 0) : 0
            map[uid] = UserGroup(id: UserGroup.id(for: uid), uid: uid, name: nameForUID(uid), kind: kind, colorSlot: slot)
        }
        return map
    }
}

/// One number per user group, keyed by `UserGroup.id`.
public struct UserValues: Codable, Sendable, Equatable {
    public var values: [String: Double]

    public init(_ values: [String: Double] = [:]) {
        self.values = values
    }

    public static let zero = UserValues()

    public subscript(id: String) -> Double {
        get { values[id] ?? 0 }
        set { values[id] = newValue }
    }

    public subscript(group: UserGroup) -> Double {
        get { self[group.id] }
        set { self[group.id] = newValue }
    }

    public var sum: Double { values.values.reduce(0, +) }

    /// Multiplies every value so that they add up to `total` (no-op when the sum is zero).
    public func scaled(toSum total: Double) -> UserValues {
        let s = sum
        guard s > 0 else { return self }
        let k = total / s
        return UserValues(values.mapValues { $0 * k })
    }

    /// Ids sorted by value, largest first.
    public func idsByValue() -> [String] {
        values.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
}
