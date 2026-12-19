import SwiftUI
import WidgetKit
import OSLog

struct UsageEntry: TimelineEntry {
    var date: Date
    var snapshot: UsageSnapshot?
    var cached = false
}

struct UsageProvider: TimelineProvider {
    private let logger = Logger(subsystem: "com.yan.CodexUsage.Widget", category: "snapshot")

    func placeholder(in context: Context) -> UsageEntry { UsageEntry(date: Date(), snapshot: nil) }

    private func load(completion: @escaping (UsageEntry) -> Void) {
        Loopback.fetch { snapshot in
            if let snapshot {
                do { try SnapshotCache.write(snapshot) }
                catch { logger.error("Widget cache write failed") }
                completion(UsageEntry(date: Date(), snapshot: snapshot))
            } else {
                let cached = SnapshotCache.read()
                completion(UsageEntry(date: Date(), snapshot: cached, cached: cached != nil))
            }
        }
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        load(completion: completion)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        load { entry in
            var entries = [entry]
            if let updated = entry.snapshot?.updatedAt {
                let staleDate = updated.addingTimeInterval(UsageDate.freshnessInterval + 1)
                if staleDate > entry.date {
                    entries.append(UsageEntry(date: staleDate, snapshot: entry.snapshot, cached: entry.cached))
                }
            }
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(60))))
        }
    }
}

struct WidgetContent: View {
    let entry: UsageEntry
    @Environment(\.widgetFamily) var family
    var body: some View {
        UsageWidgetPanel(snapshot: entry.snapshot, cached: entry.cached,
                         small: family == .systemSmall, large: family == .systemLarge, now: entry.date)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .containerBackground(UsageStyle.background, for: .widget)
            .widgetURL(URL(string: "codexusage://refresh"))
    }
}

@main struct CodexUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CodexUsageWidget", provider: UsageProvider()) { WidgetContent(entry: $0) }
            .configurationDisplayName("Codex Usage")
            .description(String(localized: "See remaining Codex usage and reset times."))
            .contentMarginsDisabled()
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
