import Foundation

struct UsageWindow: Codable {
    static let shortMinutes = 5 * 60, weeklyMinutes = 7 * 24 * 60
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
        windowDurationMins == minutes && usedPercent?.isFinite != false &&
            (resetsAt == nil || resetDate != nil)
    }
}

// Only these display fields are encoded for disk and the widget, never account or plan details.
struct UsageSnapshot: Codable {
    var updatedAt: Date
    var short, weekly: UsageWindow?
    var resets: Int?

    func isValid(now: Date = Date()) -> Bool {
        // A response without any usable value must not replace the last good snapshot.
        updatedAt.timeIntervalSince1970 > 0 && updatedAt <= now.addingTimeInterval(60) &&
            short?.isValid(minutes: UsageWindow.shortMinutes) != false &&
            weekly?.isValid(minutes: UsageWindow.weeklyMinutes) != false &&
            (resets ?? 0) >= 0 && (short?.remaining != nil || weekly?.remaining != nil || resets != nil)
    }
}

struct UsageResponse: Decodable {
    private struct Bucket: Decodable {
        let limitId: String?
        let primary, secondary: UsageWindow?
    }

    private enum Key: String, CodingKey {
        case rateLimits, rateLimitsByLimitId, rateLimitResetCredits, availableCount, codex, other

        // Unrelated products count towards a nonempty map, but may have a different schema.
        init?(stringValue: String) { self = Key(rawValue: stringValue) ?? .other }
    }

    private let windows: [UsageWindow]
    private let resets: Int?

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        func nested(_ key: Key) throws -> KeyedDecodingContainer<Key>? {
            guard root.contains(key), try !root.decodeNil(forKey: key) else { return nil }
            return try root.nestedContainer(keyedBy: Key.self, forKey: key)
        }

        // A reset-credit list can be capped or absent. Only the summary gives the count.
        resets = try nested(.rateLimitResetCredits)?.decodeIfPresent(Int.self, forKey: .availableCount)
        let products = try nested(.rateLimitsByLimitId)
        let bucket = try products?.allKeys.isEmpty == false
            ? products?.decodeIfPresent(Bucket.self, forKey: .codex)
            : root.decodeIfPresent(Bucket.self, forKey: .rateLimits)
        windows = (bucket?.limitId ?? "codex") == "codex"
            ? [bucket?.primary, bucket?.secondary].compactMap { $0 } : []
    }

    func snapshot(now: Date = Date()) -> UsageSnapshot {
        UsageSnapshot(updatedAt: now,
                      short: windows.first { $0.windowDurationMins == UsageWindow.shortMinutes },
                      weekly: windows.first { $0.windowDurationMins == UsageWindow.weeklyMinutes },
                      resets: resets)
    }
}

// The app and the sandboxed widget each own a private cache.
enum SnapshotCache {
    static let url: URL? = URL.applicationSupportDirectory
        .appending(components: Bundle.main.bundleIdentifier ?? "CodexUsageTests", "usage.json")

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
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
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
        guard snapshot != nil else { return String(localized: "Waiting") }
        return isFresh(snapshot, now: now) ? String(localized: "Synced") : String(localized: "Outdated")
    }
}
