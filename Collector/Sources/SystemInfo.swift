import Darwin
import Foundation
import WorkloadKit

enum SystemInfo {
    static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        // Some sysctls are 32-bit; the high bytes stay zero on little-endian.
        return Int(size == 4 ? Int64(Int32(truncatingIfNeeded: value)) : value)
    }

    static func sysctlValue<T: BitwiseCopyable>(_ name: String, as type: T.Type, initial: T) -> T? {
        var value = initial
        var size = MemoryLayout<T>.size
        let rc = withUnsafeMutableBytes(of: &value) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) }
        return rc == 0 ? value : nil
    }

    static func bootTime() -> Date? {
        guard let tv = sysctlValue("kern.boottime", as: timeval.self, initial: timeval()) else { return nil }
        return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1e6)
    }

    static func loadAverage() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        let n = getloadavg(&loads, 3)
        return n == 3 ? loads : []
    }

    static func thermalState() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .unknown
        }
    }

    /// Mach absolute time units → nanoseconds (1:1 on Intel, 125:3 on Apple silicon).
    static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    static func machToNanoseconds(_ t: UInt64) -> UInt64 {
        t.multipliedFullWidth(by: timebase.numer).low / timebase.denom  // fine for any realistic CPU time
    }
}
