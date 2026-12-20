import Darwin
import Foundation

/// Machine network throughput from the 64-bit interface counters (`NET_RT_IFLIST2`; the 32-bit
/// counters from `getifaddrs` wrap at 4 GB). Only physical `en*` interfaces are counted, so VPN
/// tunnels and VM bridges don't count the same traffic twice.
final class NetworkSampler {
    private var receivedCounter = RateCounter()
    private var sentCounter = RateCounter()

    func sample() -> (received: Double, sent: Double)? {
        let now = Date()
        guard let totals = Self.totals() else { return nil }
        let r = receivedCounter.rate(totals.0, at: now)
        let s = sentCounter.rate(totals.1, at: now)
        guard let r, let s else { return nil }
        return (r, s)
    }

    static func totals() -> (UInt64, UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        var rx: UInt64 = 0, tx: UInt64 = 0
        var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let msg = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(msg.ifm_index), &nameBuffer) != nil {
                        let name = String(cString: nameBuffer)
                        if name.hasPrefix("en") {
                            rx &+= msg.ifm_data.ifi_ibytes
                            tx &+= msg.ifm_data.ifi_obytes
                        }
                    }
                }
                offset += messageLength
            }
        }
        return (rx, tx)
    }
}
