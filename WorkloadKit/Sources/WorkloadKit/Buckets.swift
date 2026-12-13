import Foundation

/// The three groups every metric is attributed to. Colours: user blue, harness orange, system grey.
public enum Bucket: String, Codable, Sendable, CaseIterable {
    /// The person signed in at the console, i.e. the user running the menu bar app (Morad).
    case user
    /// Any other human account, e.g. the headless user that runs the agent harness for CI.
    case harness
    /// root, the `_`-prefixed service accounts, nobody, and the kernel.
    case system
}

/// Maps a UID to a bucket. Attribution is by the UID a process runs as, so a process the harness
/// starts through `sudo` or a root helper counts as System.
public struct BucketClassifier: Sendable, Equatable {
    public var consoleUID: UInt32

    public init(consoleUID: UInt32) {
        self.consoleUID = consoleUID
    }

    /// Human accounts on macOS start at 501. Very large values are `nobody` (-2) and similar.
    public static func isHumanUID(_ uid: UInt32) -> Bool {
        uid >= 501 && uid < 100_000
    }

    public func bucket(for uid: UInt32) -> Bucket {
        if uid == consoleUID { return .user }
        return Self.isHumanUID(uid) ? .harness : .system
    }
}

/// One number per bucket.
public struct BucketValues: Codable, Sendable, Equatable {
    public var user: Double
    public var harness: Double
    public var system: Double

    public init(user: Double = 0, harness: Double = 0, system: Double = 0) {
        self.user = user
        self.harness = harness
        self.system = system
    }

    public static let zero = BucketValues()

    public subscript(bucket: Bucket) -> Double {
        get {
            switch bucket {
            case .user: return user
            case .harness: return harness
            case .system: return system
            }
        }
        set {
            switch bucket {
            case .user: user = newValue
            case .harness: harness = newValue
            case .system: system = newValue
            }
        }
    }

    public var sum: Double { user + harness + system }

    /// Multiplies every value so that they add up to `total` (no-op when the sum is zero).
    public func scaled(toSum total: Double) -> BucketValues {
        let s = sum
        guard s > 0 else { return self }
        let k = total / s
        return BucketValues(user: user * k, harness: harness * k, system: system * k)
    }
}

/// Display names for the buckets, e.g. "Morad", "Harness", "Sys".
public struct BucketLabels: Codable, Sendable, Equatable {
    public var user: String
    public var harness: String
    public var system: String

    public init(user: String, harness: String = "Harness", system: String = "Sys") {
        self.user = user
        self.harness = harness
        self.system = system
    }

    public subscript(bucket: Bucket) -> String {
        switch bucket {
        case .user: return user
        case .harness: return harness
        case .system: return system
        }
    }
}
