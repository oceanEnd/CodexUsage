import SwiftUI
import WidgetKit
import OSLog

struct UsageEntry: TimelineEntry {
    var date = Date()
    var snapshot: UsageSnapshot?
    var cached = false
}

struct UsageProvider: TimelineProvider {
    private let logger = Logger(subsystem: "com.yan.CodexUsage.Widget", category: "snapshot")

    func placeholder(in context: Context) -> UsageEntry { UsageEntry() }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        Loopback.fetch { live in
            if let live, (try? SnapshotCache.write(live)) == nil { logger.error("Widget cache write failed") }
            let reading = live ?? SnapshotCache.read()
            completion(UsageEntry(snapshot: reading, cached: live == nil && reading != nil))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        getSnapshot(in: context) { entry in
            var entries = [entry]
            if let stale = entry.snapshot?.updatedAt.addingTimeInterval(UsageDate.freshnessInterval + 1),
               stale > entry.date {
                entries.append(UsageEntry(date: stale, snapshot: entry.snapshot, cached: entry.cached))
            }
            completion(Timeline(entries: entries, policy: .after(entry.date.addingTimeInterval(60))))
        }
    }
}

@main struct CodexUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CodexUsageWidget", provider: UsageProvider()) { entry in
            UsageWidgetPanel(snapshot: entry.snapshot, cached: entry.cached, now: entry.date)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .containerBackground(UsageStyle.background, for: .widget)
                .widgetURL(URL(string: "codexusage://refresh"))
        }.configurationDisplayName("Codex Usage")
            .description("See remaining Codex usage and reset times.")
            .contentMarginsDisabled()
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
