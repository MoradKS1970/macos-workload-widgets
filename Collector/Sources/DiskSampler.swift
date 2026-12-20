import Foundation
import IOKit

/// Disk throughput from the IOBlockStorageDriver statistics of every block device, and free space
/// of the data volume.
final class DiskSampler {
    private var readCounter = RateCounter()
    private var writeCounter = RateCounter()

    /// The writable data volume on APFS; it shares the container with the sealed system volume.
    static let volumeURL: URL = {
        let data = URL(fileURLWithPath: "/System/Volumes/Data")
        return FileManager.default.fileExists(atPath: data.path) ? data : URL(fileURLWithPath: "/")
    }()

    /// "Macintosh HD" (the system volume's name; the data volume is called "… - Data").
    static let volumeName: String? = {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey])
        return v?.volumeLocalizedName
    }()

    static let volumeTotal: UInt64 = {
        let v = try? volumeURL.resourceValues(forKeys: [.volumeTotalCapacityKey])
        return UInt64(max(v?.volumeTotalCapacity ?? 0, 0))
    }()

    static func volumeFree() -> UInt64 {
        var fs = statfs()
        guard statfs(volumeURL.path, &fs) == 0 else { return 0 }
        return UInt64(fs.f_bavail) * UInt64(fs.f_bsize)
    }

    static func volumeAvailableForImportantUsage() -> UInt64? {
        // Re-create the URL each time: URL resource values are cached per instance.
        let url = URL(fileURLWithPath: volumeURL.path)
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let bytes = v.volumeAvailableCapacityForImportantUsage, bytes > 0 else { return nil }
        return UInt64(bytes)
    }

    func sample() -> (read: Double, write: Double)? {
        let now = Date()
        let (read, written) = Self.totalBytes()
        let r = readCounter.rate(read, at: now)
        let w = writeCounter.rate(written, at: now)
        guard let r, let w else { return nil }
        return (r, w)
    }

    private static func totalBytes() -> (UInt64, UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, written: UInt64 = 0
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let stats = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            read &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            written &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (read, written)
    }
}
