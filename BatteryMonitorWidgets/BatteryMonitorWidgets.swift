import WidgetKit
import SwiftUI

struct BatterySnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedBatterySnapshot?
}

struct BatterySnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatterySnapshotEntry {
        BatterySnapshotEntry(date: Date(), snapshot: Self.placeholderSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (BatterySnapshotEntry) -> Void) {
        completion(Self.currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatterySnapshotEntry>) -> Void) {
        let entry = Self.currentEntry()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private static func currentEntry() -> BatterySnapshotEntry {
        BatterySnapshotEntry(date: Date(), snapshot: SharedBatteryStore.load())
    }

    private static func placeholderSnapshot() -> SharedBatterySnapshot {
        SharedBatterySnapshot(
            date: Date(),
            batteryLevel: 0.54,
            powerState: .unplugged,
            timeToEmpty: 97 * 60,
            timeToFull: nil,
            usesPrivateAPI: true
        )
    }
}

struct BatteryTimeLockscreenView: View {
    let entry: BatterySnapshotEntry

    var body: some View {
        Text(entry.date, style: .time)
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetAccentable()
    }
}

struct BatteryDateStatusView: View {
    let entry: BatterySnapshotEntry

    var body: some View {
        Text(statusLine)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dateLine: String {
        entry.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var statusLine: String {
        guard let snapshot = entry.snapshot else {
            return "Estimating…"
        }
        let duration = BatteryWidgetFormatter.durationText(
            timeToEmpty: snapshot.timeToEmpty,
            timeToFull: snapshot.timeToFull,
            powerState: snapshot.powerState
        )
        return "\(dateLine) • \(duration)"
    }
}

enum BatteryWidgetFormatter {
    static func durationText(timeToEmpty: TimeInterval?, timeToFull: TimeInterval?, powerState: BatteryPowerState) -> String {
        switch powerState {
        case .unplugged:
            return labelFor(seconds: timeToEmpty, suffix: "till dead")
        case .charging:
            return labelFor(seconds: timeToFull, suffix: "till full")
        case .full:
            return "Full"
        case .unknown:
            return "Estimating…"
        }
    }

    private static func labelFor(seconds: TimeInterval?, suffix: String) -> String {
        guard let seconds, seconds > 0 else {
            return "Estimating…"
        }
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)hr \(minutes)m \(suffix)"
        }
        return "\(minutes)m \(suffix)"
    }
}

struct BatteryTimeWidget: Widget {
    let kind: String = "BatteryTimeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatterySnapshotProvider()) { entry in
            BatteryTimeLockscreenView(entry: entry)
        }
        .configurationDisplayName("Time")
        .description("Shows the current time on your lock screen.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BatteryStatusWidget: Widget {
    let kind: String = "BatteryStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatterySnapshotProvider()) { entry in
            BatteryDateStatusView(entry: entry)
        }
        .configurationDisplayName("Date + Battery Status")
        .description("Shows the date and time until full or empty.")
        .supportedFamilies([.accessoryRectangular])
    }
}

@main
struct BatteryWidgets: WidgetBundle {
    var body: some Widget {
        BatteryTimeWidget()
        BatteryStatusWidget()
    }
}
