import Foundation

/// Which processes count as agent sessions, builds and container VMs for the Activity widget.
/// Each pattern matches a process's executable name or its script detail ("node · claude" matches
/// "claude"), case-insensitively. A trailing `*` makes it a prefix match ("qemu-system*").
public struct HarnessRules: Codable, Sendable, Equatable {
    /// Agent processes, counted for harness users only.
    public var agentPatterns: [String]
    /// Build drivers, counted for harness users only. Only the outermost matching process of a tree
    /// counts, so one `xcodebuild` with forty `swift-frontend` children is one build.
    public var buildPatterns: [String]
    /// Virtual machine processes (Docker Desktop, Apple `container`, Tart, UTM, ...), counted for every user.
    public var vmPatterns: [String]

    public init(agentPatterns: [String], buildPatterns: [String], vmPatterns: [String]) {
        self.agentPatterns = agentPatterns
        self.buildPatterns = buildPatterns
        self.vmPatterns = vmPatterns
    }

    public static let `default` = HarnessRules(
        agentPatterns: ["claude"],
        buildPatterns: ["xcodebuild", "swift-build", "swift-test", "cargo", "make", "gmake", "ninja", "bazel", "gradle"],
        vmPatterns: ["com.apple.Virtualization.VirtualMachine", "qemu-system*", "vfkit", "krunkit"]
    )

    /// Parses a comma or newline separated list as typed in Settings.
    public static func parseList(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func matches(_ process: ProcessStats, _ patterns: [String]) -> Bool {
        let candidates = [process.name, process.detail].compactMap { $0?.lowercased() }
        for raw in patterns {
            let pattern = raw.lowercased()
            if pattern.hasSuffix("*") {
                let prefix = String(pattern.dropLast())
                if candidates.contains(where: { $0.hasPrefix(prefix) }) { return true }
            } else if candidates.contains(pattern) {
                return true
            }
        }
        return false
    }
}
