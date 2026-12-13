import SwiftUI
import WidgetKit
import WorkloadKit

@main
struct WorkloadWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MachineWidget()
        ActivityWidget()
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nil when the menu bar app has not written anything yet (or the App Group is unavailable).
    let snapshot: WidgetSnapshot?
}

/// Reads the snapshot the menu bar app writes to the App Group. The app also asks WidgetKit to reload
/// about once a minute; the timeline policy is the fallback if those reloads are throttled.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        // The widget gallery shows the mockup values until real data exists.
        let real = SnapshotStore.appGroup()?.read()
        completion(SnapshotEntry(date: Date(), snapshot: real ?? (context.isPreview ? SampleData.snapshot() : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let entry = SnapshotEntry(date: now, snapshot: SnapshotStore.appGroup()?.read())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(5 * 60))))
    }
}

struct MachineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WorkloadConstants.machineWidgetKind, provider: SnapshotProvider()) { entry in
            WidgetContainer {
                if let snapshot = entry.snapshot {
                    MachineLargeView(snapshot: snapshot, now: entry.date)
                } else {
                    NoDataView(title: "Workload")
                }
            }
        }
        .configurationDisplayName("Workload")
        .description("CPU history by user, memory, disk, network, GPU, thermal state and power.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WorkloadConstants.activityWidgetKind, provider: SnapshotProvider()) { entry in
            WidgetContainer {
                if let snapshot = entry.snapshot {
                    ActivityLargeView(snapshot: snapshot, now: entry.date)
                } else {
                    NoDataView(title: "Activity")
                }
            }
        }
        .configurationDisplayName("Activity")
        .description("Agent sessions, running builds and VMs of the harness user, and the busiest processes.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

/// Mockup padding (14 × 16) instead of the system content margins, to fit the layout.
struct WidgetContainer<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .containerBackground(.background, for: .widget)
    }
}

#Preview("Workload", as: .systemLarge) {
    MachineWidget()
} timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
}

#Preview("Activity", as: .systemLarge) {
    ActivityWidget()
} timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
}
