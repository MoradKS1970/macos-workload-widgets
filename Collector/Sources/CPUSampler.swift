import Darwin
import Foundation
import IOKit
import WorkloadKit

/// Whole-machine CPU from per-core tick counters (`host_processor_info`), split into performance
/// and efficiency cores.
final class CPUSampler {
    private struct Ticks {
        var busy: UInt32
        var total: UInt32
    }

    private let host = mach_host_self()
    private var previous: [Ticks] = []
    /// Core type per logical CPU, "P" or "E". Empty on machines without core types.
    private lazy var coreTypes: [Character] = Self.readCoreTypes()

    func sample() -> CPUStats? {
        let current = readTicks()
        defer { previous = current }
        guard !current.isEmpty, previous.count == current.count else { return nil }

        var busy = 0.0, total = 0.0
        var pBusy = 0.0, pTotal = 0.0, eBusy = 0.0, eTotal = 0.0
        for i in current.indices {
            // The counters are 32-bit and wrap; wrapping subtraction gives the right delta.
            let db = Double(current[i].busy &- previous[i].busy)
            let dt = Double(current[i].total &- previous[i].total)
            busy += db
            total += dt
            if i < coreTypes.count {
                if coreTypes[i] == "P" { pBusy += db; pTotal += dt } else { eBusy += db; eTotal += dt }
            }
        }
        return CPUStats(total: total > 0 ? busy / total : 0,
                        performance: pTotal > 0 ? pBusy / pTotal : nil,
                        efficiency: eTotal > 0 ? eBusy / eTotal : nil,
                        logicalCores: current.count)
    }

    private func readTicks() -> [Ticks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(cpuCount)).map { cpu in
            func t(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[cpu * stride + Int(state)]) }
            let user = t(CPU_STATE_USER), system = t(CPU_STATE_SYSTEM), nice = t(CPU_STATE_NICE), idle = t(CPU_STATE_IDLE)
            let busy = user &+ system &+ nice
            return Ticks(busy: busy, total: busy &+ idle)
        }
    }

    /// Reads "cluster-type" ("E" or "P") for each CPU from the device tree. Falls back to the
    /// perflevel sysctls, assuming efficiency cores are numbered first (true on Apple silicon so far).
    private static func readCoreTypes() -> [Character] {
        var types: [Int: Character] = [:]
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        if cpus != 0 {
            defer { IOObjectRelease(cpus) }
            var iterator: io_iterator_t = 0
            if IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                var index = 0
                while case let entry = IOIteratorNext(iterator), entry != 0 {
                    defer { IOObjectRelease(entry); index += 1 }
                    guard let typeData = property(entry, "cluster-type"),
                          let first = typeData.first.map({ Character(UnicodeScalar($0)) }),
                          first == "P" || first == "E" else { continue }
                    var cpuID = index
                    if let idData = property(entry, "logical-cpu-id"), idData.count >= 4 {
                        cpuID = Int(idData.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
                    }
                    types[cpuID] = first
                }
            }
        }
        if !types.isEmpty, let maxID = types.keys.max() {
            return (0...maxID).map { types[$0] ?? "P" }
        }
        let p = SystemInfo.sysctlInt("hw.perflevel0.logicalcpu") ?? 0
        let e = SystemInfo.sysctlInt("hw.perflevel1.logicalcpu") ?? 0
        guard p > 0, e > 0 else { return [] }
        return Array(repeating: "E", count: e) + Array(repeating: "P", count: p)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Data? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data
    }
}
