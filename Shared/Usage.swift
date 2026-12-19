import Foundation

struct UsageWindow: Codable {
    static let shortMinutes = 5 * 60
    static let weeklyMinutes = 7 * 24 * 60

    var usedPercent: Double?
    var windowDurationMins: Int?
    var resetsAt: Double?

    var remaining: Int? {
        guard let usedPercent, usedPercent.isFinite else { return nil }
        return Int(max(0, min(100, 100 - usedPercent)).rounded())
    }

    var resetDate: Date? {
        // The protocol uses Unix seconds. Reject milliseconds and out-of-range dates.
        guard let resetsAt, resetsAt > 0, resetsAt < 253_402_300_800 else { return nil }
        return Date(timeIntervalSince1970: resetsAt)
    }

    fileprivate func isValid(minutes: Int) -> Bool {
        windowDurationMins == minutes &&
            (usedPercent == nil || remaining != nil) &&
            (resetsAt == nil || resetDate != nil)
    }
}

// Keep the display model independent of account IDs, plans and credit details.
// Only this allowlist of fields is encoded for disk and the widget.
struct UsageSnapshot: Codable {
    var updatedAt: Date
    var short: UsageWindow?
    var weekly: UsageWindow?
    var resets: Int?

    func isValid(now: Date = Date()) -> Bool {
        guard updatedAt.timeIntervalSince1970 > 0, updatedAt <= now.addingTimeInterval(60),
              short?.isValid(minutes: UsageWindow.shortMinutes) != false,
              weekly?.isValid(minutes: UsageWindow.weeklyMinutes) != false,
              (resets ?? 0) >= 0 else { return false }

        // A response without any usable value must not replace the last good snapshot.
        return short?.remaining != nil || weekly?.remaining != nil || resets != nil
    }
}

struct UsageResponse: Decodable {
    private struct Bucket: Decodable {
        let limitId: String?
        let primary: UsageWindow?
        let secondary: UsageWindow?
    }

    private struct ResetCredits: Decodable {
        let availableCount: Int?
    }

    private enum CodingKeys: String, CodingKey {
        case rateLimits, rateLimitsByLimitId, rateLimitResetCredits
    }

    // Retain unknown keys when checking whether a multi-product response is empty.
    private struct LimitID: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    private let bucket: Bucket?
    private let resets: Int?

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // A reset-credit list can be capped or absent. Only the summary gives the count.
        resets = try values.decodeIfPresent(ResetCredits.self, forKey: .rateLimitResetCredits)?.availableCount
        let selected: Bucket?
        if values.contains(.rateLimitsByLimitId), try !values.decodeNil(forKey: .rateLimitsByLimitId) {
            let buckets = try values.nestedContainer(keyedBy: LimitID.self, forKey: .rateLimitsByLimitId)
            // Skip unrelated products even if their payload uses a different schema.
            selected = try buckets.allKeys.isEmpty
                ? values.decodeIfPresent(Bucket.self, forKey: .rateLimits)
                : buckets.decodeIfPresent(Bucket.self, forKey: LimitID(stringValue: "codex"))
        } else {
            selected = try values.decodeIfPresent(Bucket.self, forKey: .rateLimits)
        }
        bucket = selected?.limitId == nil || selected?.limitId == "codex" ? selected : nil
    }

    func snapshot(now: Date = Date()) -> UsageSnapshot {
        let windows = [bucket?.primary, bucket?.secondary].compactMap { $0 }
        return UsageSnapshot(
            updatedAt: now,
            short: windows.first { $0.windowDurationMins == UsageWindow.shortMinutes },
            weekly: windows.first { $0.windowDurationMins == UsageWindow.weeklyMinutes },
            resets: resets
        )
    }
}

// The app and the sandboxed widget each own a private cache.
enum SnapshotCache {
    static var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "CodexUsageTests", isDirectory: true)
            .appendingPathComponent("usage.json")
    }

    static func read(from url: URL? = SnapshotCache.url) -> UsageSnapshot? {
        guard let url, let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        let limit = 16 * 1024
        guard let data = try? file.read(upToCount: limit + 1), data.count <= limit,
              let snapshot = try? JSONDecoder().decode(UsageSnapshot.self, from: data),
              snapshot.isValid() else { return nil }
        return snapshot
    }

    static func write(_ snapshot: UsageSnapshot, to url: URL? = SnapshotCache.url) throws {
        guard snapshot.isValid() else { throw CocoaError(.coderInvalidValue) }
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}

enum UsageDate {
    static let freshnessInterval: TimeInterval = 900

    static func reset(_ date: Date, now: Date = Date(), calendar: Calendar = .current,
                      locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let isChinese = locale.language.languageCode?.identifier == "zh"
        let dateFormat = isChinese ? "M月d日 HH:mm" : "MMM d HH:mm"
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : dateFormat
        return formatter.string(from: date)
    }

    static func isFresh(_ snapshot: UsageSnapshot?, now: Date) -> Bool {
        guard let snapshot, snapshot.isValid(now: now) else { return false }
        return now.timeIntervalSince(snapshot.updatedAt) <= freshnessInterval
    }

    static func status(_ snapshot: UsageSnapshot?, now: Date) -> String {
        guard snapshot != nil else { return NSLocalizedString("Waiting", comment: "") }
        return isFresh(snapshot, now: now)
            ? NSLocalizedString("Synced", comment: "")
            : NSLocalizedString("Outdated", comment: "")
    }
}
