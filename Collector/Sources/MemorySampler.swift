import Darwin
import Foundation
import WorkloadKit

/// Machine memory from `host_statistics64`, swap from `vm.swapusage`, pressure from
/// `kern.memorystatus_vm_pressure_level`.
final class MemorySampler {
    private let host = mach_host_self()
    private let pageSize = UInt64(getpagesize())
    private let total = UInt64(SystemInfo.sysctlInt("hw.memsize") ?? 0)

    func sample() -> MemoryStats {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var used: UInt64 = 0, compressed: UInt64 = 0
        if kr == KERN_SUCCESS {
            // Activity Monitor: Memory Used = App Memory + Wired + Compressed,
            // App Memory = internal (anonymous) pages - purgeable pages.
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            let app = internalPages > purgeable ? internalPages - purgeable : 0
            compressed = UInt64(stats.compressor_page_count) * pageSize
            used = (app + UInt64(stats.wire_count)) * pageSize + compressed
        }

        let swap = SystemInfo.sysctlValue("vm.swapusage", as: xsw_usage.self, initial: xsw_usage())
        let pressureLevel = SystemInfo.sysctlInt("kern.memorystatus_vm_pressure_level") ?? 0

        return MemoryStats(total: total, used: min(used, total), compressed: compressed,
                           swapUsed: swap?.xsu_used ?? 0,
                           pressure: MemoryPressure(sysctlLevel: Int32(truncatingIfNeeded: pressureLevel)))
    }
}
