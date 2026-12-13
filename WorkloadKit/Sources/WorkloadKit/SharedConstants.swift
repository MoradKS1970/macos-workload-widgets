import Foundation

public enum WorkloadConstants {
    /// launchd label and Mach service name of the root collector. Must match
    /// Collector/Launchd/com.moradks.WorkloadMonitor.Collector.plist and the collector's bundle identifier.
    public static let collectorMachService = "com.moradks.WorkloadMonitor.Collector"
    /// File name of the launchd plist inside WorkloadMonitor.app/Contents/Library/LaunchDaemons/.
    public static let collectorPlistName = "com.moradks.WorkloadMonitor.Collector.plist"
    /// Bundle identifier of the menu bar app, the only client the collector accepts.
    public static let appBundleIdentifier = "com.moradks.WorkloadMonitor"
    /// Info.plist key carrying the App Group identifier. The value comes from the WM_APP_GROUP build
    /// setting (Config/Signing.xcconfig), which includes the team prefix when a team is set.
    public static let appGroupInfoKey = "WMAppGroupIdentifier"
    public static let fallbackAppGroup = "com.moradks.WorkloadMonitor"
    public static let snapshotFileName = "snapshot.json"
    /// Widget kinds, used for reloading timelines.
    public static let machineWidgetKind = "WorkloadMachineLarge"
    public static let activityWidgetKind = "WorkloadActivityLarge"
    /// Bump when the XPC payload changes incompatibly.
    public static let collectorVersion = "1.0"

    /// The App Group identifier for this build, read from the main bundle's Info.plist.
    public static var appGroupIdentifier: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: appGroupInfoKey) as? String,
           !value.isEmpty, !value.contains("$(") {
            return value
        }
        return fallbackAppGroup
    }
}
