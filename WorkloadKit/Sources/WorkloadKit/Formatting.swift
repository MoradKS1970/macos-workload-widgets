import Foundation

/// Number formatting shared by the widgets and the menu bar popover. Memory uses binary units
/// (as Activity Monitor does), disk sizes and transfer rates use decimal units (as Finder does).
public enum Format {
    /// 0.72 → "72%".
    public static func percent(_ fraction: Double) -> String {
        "\(Int((max(fraction, 0) * 100).rounded()))%"
    }

    /// 0.41 → "41" (for legends where the % sign would crowd the line).
    public static func percentNumber(_ fraction: Double) -> String {
        "\(Int((max(fraction, 0) * 100).rounded()))"
    }

    /// Cores → Activity Monitor style process CPU: 2.12 → "212%".
    public static func processCPU(_ cores: Double) -> String {
        "\(Int((max(cores, 0) * 100).rounded()))%"
    }

    /// Memory: "23.4 GB"; below 1 GiB in MB: "512 MB".
    public static func memory(_ bytes: Double) -> String {
        if bytes < 1_073_741_824 { return "\(Int((max(bytes, 0) / 1_048_576).rounded())) MB" }
        return "\(memoryGB(bytes)) GB"
    }

    /// GiB with one decimal, without the unit: "23.4".
    public static func memoryGB(_ bytes: Double) -> String {
        String(format: "%.1f", max(bytes, 0) / 1_073_741_824)
    }

    public static func memoryGB(_ bytes: UInt64) -> String { memoryGB(Double(bytes)) }

    public static func memory(_ bytes: UInt64) -> String { memory(Double(bytes)) }

    /// Total RAM: 34359738368 → "32 GB".
    public static func memoryTotal(_ bytes: UInt64) -> String {
        "\(Int((Double(bytes) / 1_073_741_824).rounded())) GB"
    }

    /// Disk sizes, decimal: "412 GB", "1 TB", "18 GB".
    public static func diskSize(_ bytes: UInt64) -> String {
        let b = Double(bytes)
        if b >= 1e12 {
            let tb = b / 1e12
            return tb >= 10 || tb.rounded() == tb ? "\(Int(tb.rounded())) TB" : String(format: "%.1f TB", tb)
        }
        if b >= 1e9 { return "\(Int((b / 1e9).rounded())) GB" }
        return "\(Int((b / 1e6).rounded())) MB"
    }

    /// Transfer rate number in MB/s without the unit: 48_200_000 → "48.2", 84_000_000 → "84".
    public static func rateNumber(_ bytesPerSecond: Double) -> String {
        let mb = max(bytesPerSecond, 0) / 1e6
        if mb >= 100 { return "\(Int(mb.rounded()))" }
        if mb >= 10 && mb.rounded() == mb { return "\(Int(mb))" }
        return String(format: "%.1f", mb)
    }

    /// "48.2 MB/s"; small values in KB/s.
    public static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond < 1e5 { return "\(Int((max(bytesPerSecond, 0) / 1e3).rounded())) KB/s" }
        return "\(rateNumber(bytesPerSecond)) MB/s"
    }

    /// Uptime: "12d 4h", "5h 12m", "8m".
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(seconds, 0))
        let d = s / 86_400, h = (s % 86_400) / 3_600, m = (s % 3_600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    /// 4812 → "4,812".
    public static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// "21 W", "3.4 W", "0.4 W": an idle Apple silicon SoC draws well under a watt.
    public static func watts(_ w: Double) -> String {
        w >= 10 ? "\(Int(w.rounded())) W" : String(format: "%.1f W", max(w, 0))
    }
}
