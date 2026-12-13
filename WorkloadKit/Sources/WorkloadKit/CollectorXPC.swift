import Foundation

#if canImport(ObjectiveC)
/// XPC interface of the root collector. Read-only: the daemon only ever hands out measurements.
/// The sample travels as JSON-encoded `RawSample` so both sides share one Codable definition.
@objc public protocol CollectorXPCProtocol {
    /// Replies with a JSON `RawSample`, or nil and an error message.
    func fetchSample(reply: @escaping (Data?, String?) -> Void)
    func collectorVersion(reply: @escaping (String) -> Void)
}
#endif

public enum RawSampleCoding {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
