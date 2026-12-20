import Foundation

// Only these display names can cross the app/widget bridge. Never persist a raw plan code.
enum UsagePlan: String, Codable {
    case free, go, plus, pro, team, business, enterprise, edu

    var displayName: String { rawValue.capitalized }

    init?(reported code: String?) {
        guard let code = code?.lowercased() else { return nil }
        switch code {
        case "prolite", "promax": self = .pro
        case "self_serve_business_prolite", "self_serve_business_usage_based": self = .business
        case "ent26", "enterprise_cbp_automation", "enterprise_cbp_usage_based": self = .enterprise
        case "edu_plus", "edu_pro": self = .edu
        default: self.init(rawValue: code)
        }
    }
}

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

    fileprivate var isValid: Bool {
        (windowDurationMins ?? 1) > 0 && usedPercent?.isFinite != false &&
            (resetsAt == nil || resetDate != nil)
    }
}

// Keep the original v1 slots so a widget can still read its cache after an upgrade.
struct UsageSnapshot: Codable {
    var updatedAt: Date
    var short, weekly: UsageWindow?
    var resets: Int?
    var plan: UsagePlan? = nil
    var extra: [UsageWindow]? = nil

    private var readings: [UsageWindow] { [short, weekly].compactMap { $0 } + (extra ?? []) }

    // The API returns at most two windows. Put a quota without a known duration last.
    var windows: [UsageWindow] {
        var seen = Set<Int?>()
        let unique = readings.filter {
            $0.isValid && $0.remaining != nil && seen.insert($0.windowDurationMins).inserted
        }
        return Array(unique.sorted { lhs, rhs in
            guard let minutes = lhs.windowDurationMins else { return false }
            return rhs.windowDurationMins.map { minutes < $0 } ?? true
        }.prefix(2))
    }

    func isValid(now: Date = Date()) -> Bool {
        let values = readings
        guard updatedAt.timeIntervalSince1970 > 0, updatedAt <= now.addingTimeInterval(60),
              (resets ?? 0) >= 0, values.count <= 2, values.allSatisfy(\.isValid) else { return false }
        if let short, short.windowDurationMins != UsageWindow.shortMinutes { return false }
        if let weekly, weekly.windowDurationMins != UsageWindow.weeklyMinutes { return false }
        return plan != nil || resets != nil || values.contains { $0.remaining != nil }
    }
}

struct UsageResponse: Decodable {
    private struct Bucket: Decodable {
        let limitId, planType: String?
        let primary, secondary: UsageWindow?
    }

    private enum Key: String, CodingKey {
        case rateLimits, rateLimitsByLimitId, rateLimitResetCredits, availableCount, codex, other

        // Unrelated products count towards a nonempty map, but may have a different schema.
        init?(stringValue: String) { self = Key(rawValue: stringValue) ?? .other }
    }

    private let windows: [UsageWindow]
    private let resets: Int?
    private let plan: UsagePlan?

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
        let codex = (bucket?.limitId ?? "codex") == "codex" ? bucket : nil
        plan = UsagePlan(reported: codex?.planType)
        windows = [codex?.primary, codex?.secondary].compactMap { $0 }.filter { $0.remaining != nil }
    }

    func snapshot(now: Date = Date()) -> UsageSnapshot {
        var result = UsageSnapshot(updatedAt: now, resets: resets, plan: plan)
        for window in windows {
            switch window.windowDurationMins {
            case UsageWindow.shortMinutes: result.short = result.short ?? window
            case UsageWindow.weeklyMinutes: result.weekly = result.weekly ?? window
            default: result.extra = (result.extra ?? []) + [window]
            }
        }
        return result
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
