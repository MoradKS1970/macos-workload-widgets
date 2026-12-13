import Foundation
import WorkloadKit

/// Talks to the root collector over its privileged Mach service.
final class CollectorClient {
    enum ClientError: LocalizedError {
        case unavailable(String)
        case collector(String)
        case badReply

        var errorDescription: String? {
            switch self {
            case .unavailable(let why): return "Collector not reachable: \(why)"
            case .collector(let message): return "Collector error: \(message)"
            case .badReply: return "Collector sent an unreadable sample"
            }
        }
    }

    private var connection: NSXPCConnection?
    private let lock = NSLock()

    private func currentConnection() -> NSXPCConnection {
        lock.lock(); defer { lock.unlock() }
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: WorkloadConstants.collectorMachService, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: CollectorXPCProtocol.self)
        c.invalidationHandler = { [weak self] in self?.reset() }
        c.interruptionHandler = { [weak self] in self?.reset() }
        c.resume()
        connection = c
        return c
    }

    private func reset() {
        lock.lock(); defer { lock.unlock() }
        connection?.invalidationHandler = nil
        connection?.interruptionHandler = nil
        connection?.invalidate()
        connection = nil
    }

    /// Fetches one sample. The completion runs on an arbitrary queue, exactly once.
    func fetch(_ completion: @escaping (Result<RawSample, Error>) -> Void) {
        let once = Once(completion)
        let proxy = currentConnection().remoteObjectProxyWithErrorHandler { error in
            once.call(.failure(ClientError.unavailable(error.localizedDescription)))
        }
        guard let collector = proxy as? CollectorXPCProtocol else {
            once.call(.failure(ClientError.unavailable("bad proxy")))
            return
        }
        collector.fetchSample { data, message in
            if let message {
                once.call(.failure(ClientError.collector(message)))
            } else if let data, let sample = try? RawSampleCoding.decoder.decode(RawSample.self, from: data) {
                once.call(.success(sample))
            } else {
                once.call(.failure(ClientError.badReply))
            }
        }
    }

    private final class Once {
        private var completion: ((Result<RawSample, Error>) -> Void)?
        private let lock = NSLock()
        init(_ completion: @escaping (Result<RawSample, Error>) -> Void) { self.completion = completion }
        func call(_ result: Result<RawSample, Error>) {
            lock.lock(); let c = completion; completion = nil; lock.unlock()
            c?(result)
        }
    }
}
