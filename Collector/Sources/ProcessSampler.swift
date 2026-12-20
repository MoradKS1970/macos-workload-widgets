import Darwin
import Foundation
import WorkloadKit

/// Per-process CPU, memory, disk I/O and thread counts for every process on the machine. Needs root
/// to read processes of other users.
final class ProcessSampler {
    private struct Previous {
        var startAbsTime: UInt64
        var cpuNanoseconds: UInt64
        var diskRead: UInt64
        var diskWritten: UInt64
    }

    private struct Identity {
        var startAbsTime: UInt64
        var name: String
        var detail: String?
    }

    private var previous: [pid_t: Previous] = [:]
    /// Names and argv-derived details only change on exec, so they are cached per process start.
    private var identities: [pid_t: Identity] = [:]
    private var lastTime: UInt64 = 0

    /// Interpreters whose processes are named after the script they run ("node · claude").
    static let interpreters: Set<String> = ["node", "python", "python3", "Python", "ruby", "bun", "deno", "perl", "java"]

    func sample() -> [ProcessStats] {
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsed = lastTime > 0 ? Double(now - lastTime) : 0
        lastTime = now

        var current: [pid_t: Previous] = [:]
        var currentIdentities: [pid_t: Identity] = [:]
        var result: [ProcessStats] = []
        let pids = Self.allPIDs()
        result.reserveCapacity(pids.count)
        current.reserveCapacity(pids.count)

        for pid in pids {
            guard let usage = Self.rusage(pid) else { continue }
            let task = Self.taskAllInfo(pid)
            let cpuNs = SystemInfo.machToNanoseconds(usage.ri_user_time &+ usage.ri_system_time)
            let snapshot = Previous(startAbsTime: usage.ri_proc_start_abstime, cpuNanoseconds: cpuNs,
                                    diskRead: usage.ri_diskio_bytesread, diskWritten: usage.ri_diskio_byteswritten)
            current[pid] = snapshot

            var cpu = 0.0, readRate = 0.0, writeRate = 0.0
            if elapsed > 0, let prev = previous[pid], prev.startAbsTime == snapshot.startAbsTime {
                let seconds = elapsed / 1e9
                cpu = Double(cpuNs &- prev.cpuNanoseconds) / elapsed
                readRate = Double(snapshot.diskRead &- prev.diskRead) / seconds
                writeRate = Double(snapshot.diskWritten &- prev.diskWritten) / seconds
                if cpu < 0 || cpu > 1024 { cpu = 0 }   // pid reuse or counter glitch
                if readRate < 0 || readRate > 1e11 { readRate = 0 }
                if writeRate < 0 || writeRate > 1e11 { writeRate = 0 }
            }

            let identity: Identity
            if let cached = identities[pid], cached.startAbsTime == snapshot.startAbsTime {
                identity = cached
            } else {
                identity = Self.identify(pid, task: task, start: snapshot.startAbsTime)
            }
            currentIdentities[pid] = identity

            result.append(ProcessStats(
                pid: pid,
                ppid: task.map { Int32(bitPattern: $0.pbsd.pbi_ppid) } ?? 0,
                uid: task?.pbsd.pbi_uid ?? 0,
                name: identity.name,
                detail: identity.detail,
                cpu: cpu,
                memory: usage.ri_phys_footprint,
                diskReadBytesPerSecond: readRate,
                diskWriteBytesPerSecond: writeRate,
                threads: task.map { $0.ptinfo.pti_threadnum } ?? 0,
                startTime: task.map { Date(timeIntervalSince1970: Double($0.pbsd.pbi_start_tvsec) + Double($0.pbsd.pbi_start_tvusec) / 1e6) }
            ))
        }
        previous = current
        identities = currentIdentities
        return result
    }

    // MARK: - libproc

    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 256)
        let count = pids.withUnsafeMutableBufferPointer { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count * MemoryLayout<pid_t>.size))
        }
        guard count > 0 else { return [] }
        return Array(pids.prefix(Int(count)))
    }

    static func rusage(_ pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return rc == 0 ? info : nil
    }

    static func taskAllInfo(_ pid: pid_t) -> proc_taskallinfo? {
        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        let rc = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size)
        return rc == size ? info : nil
    }

    private static func identify(_ pid: pid_t, task: proc_taskallinfo?, start: UInt64) -> Identity {
        var name = ""
        if let task {
            name = cString(task.pbsd.pbi_name)
            if name.isEmpty { name = cString(task.pbsd.pbi_comm) }
        }
        // pbi_name is cut at 32 characters ("com.apple.Virtualization.Virtual"); the path is not.
        if name.count >= 15 || name.isEmpty, let path = executablePath(pid) {
            name = (path as NSString).lastPathComponent
        }
        if name.isEmpty { name = pid == 0 ? "kernel_task" : "pid \(pid)" }

        var detail: String?
        if interpreters.contains(name) {
            detail = scriptName(arguments(pid))
        }
        return Identity(startAbsTime: start, name: name, detail: detail)
    }

    static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(cString: buffer) : nil
    }

    /// argv of a process via `KERN_PROCARGS2`: argc, the exec path, padding, then argv.
    static func arguments(_ pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = SystemInfo.sysctlInt("kern.argmax") ?? 262_144
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        // Skip the exec path and the NUL padding after it.
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var args: [String] = []
        while args.count < Int(argc), index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            args.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return args
    }

    /// The script an interpreter runs, as a short name: ".../@anthropic-ai/claude-code/cli.js" → "claude",
    /// "/usr/local/bin/claude" → "claude", "manage.py" → "manage".
    static func scriptName(_ args: [String]) -> String? {
        guard let script = args.dropFirst().first(where: { !$0.hasPrefix("-") }) else { return nil }
        if script.contains("claude-code") || (script as NSString).lastPathComponent == "claude" { return "claude" }
        var components = (script as NSString).pathComponents
        var base = ((components.last ?? script) as NSString).deletingPathExtension
        let generic: Set<String> = ["cli", "index", "main", "bin", "run", "start", "server", "app"]
        let containers: Set<String> = ["dist", "bin", "lib", "build", "src", "out"]
        if generic.contains(base) {
            components.removeLast()
            while let last = components.last, containers.contains(last) { components.removeLast() }
            if let parent = components.last, parent != "/" { base = parent }
        }
        return base.isEmpty ? nil : String(base.prefix(24))
    }

    private static func cString<T>(_ tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
