import Foundation
import Security
import WorkloadKit

final class CollectorService: NSObject, NSXPCListenerDelegate, CollectorXPCProtocol {
    static let idleExitSeconds: TimeInterval = 300

    private let sampler: Sampler
    private let lock = NSLock()
    private var lastRequest = Date()

    init(sampler: Sampler) {
        self.sampler = sampler
    }

    var secondsSinceLastRequest: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return Date().timeIntervalSince(lastRequest)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: CollectorXPCProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func fetchSample(reply: @escaping (Data?, String?) -> Void) {
        lock.lock(); lastRequest = Date(); lock.unlock()
        sampler.latest { result in
            switch result {
            case .success(let data): reply(data, nil)
            case .failure(let error): reply(nil, String(describing: error))
            }
        }
    }

    func collectorVersion(reply: @escaping (String) -> Void) {
        reply(WorkloadConstants.collectorVersion)
    }
}

/// Builds the code-signing requirement a client must meet: the menu bar app's bundle identifier,
/// signed by the same team as this daemon. With ad-hoc signing (no team) only the identifier can be
/// checked, which is weaker; the interface is read-only, so the exposure is limited to the metrics.
enum ClientRequirement {
    static func make() -> String? {
        let id = WorkloadConstants.appBundleIdentifier
        if let team = ownTeamIdentifier() {
            return "identifier \"\(id)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        }
        collectorLog("warning: collector has no signing team (ad-hoc build); accepting clients by identifier only")
        return "identifier \"\(id)\""
    }

    static func ownTeamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
