import Foundation

if CommandLine.arguments.dropFirst().first == "app-server" {
    try MockServer.run(ProcessInfo.processInfo.environment["FIXTURE"] ?? "")
    exit(0)
}

let reference = Date(timeIntervalSince1970: 1_700_000_000)

func decode(_ json: String) throws -> UsageSnapshot {
    try JSONDecoder().decode(UsageResponse.self, from: Data(json.utf8)).snapshot(now: reference)
}

func testUsage() throws {
    let swapped = try decode(MockServer.usage)
    precondition(swapped.short?.remaining == 72 && swapped.weekly?.remaining == 45)
    precondition(swapped.resets == 3 && swapped.updatedAt == reference)
    precondition(swapped.short?.resetDate?.timeIntervalSince1970 == 1_789_834_038)
    precondition(swapped.weekly?.resetDate == nil)
    precondition(swapped.isValid(now: reference))

    let legacy = #"{"primary":{"usedPercent":10,"windowDurationMins":300}}"#
    for map in ["null", "{}"] {
        let single = try decode("""
        {"rateLimits":\(legacy),"rateLimitsByLimitId":\(map),"rateLimitResetCredits":{"availableCount":0,"credits":null}}
        """)
        precondition(single.short?.remaining == 90 && single.resets == 0)
    }
    let unrelated = try decode("""
    {"rateLimits":\(legacy),"rateLimitsByLimitId":{"other":\(legacy)}}
    """)
    precondition(unrelated.short == nil && !unrelated.isValid(now: reference))
    let wrongID = try decode("""
    {"rateLimits":{"limitId":"other","primary":{"usedPercent":10,"windowDurationMins":300}}}
    """)
    precondition(wrongID.short == nil)
    let unknown = try decode("""
    {"rateLimits":{"primary":{"usedPercent":10},"secondary":{"usedPercent":90,"windowDurationMins":60}}}
    """)
    precondition(unknown.short == nil && unknown.weekly == nil)
    let onlyReset = try decode(#"{"rateLimitResetCredits":{"availableCount":0}}"#)
    precondition(onlyReset.isValid(now: reference) && onlyReset.resets == 0)
    let missing = try decode("{}")
    precondition(!missing.isValid(now: reference))
    precondition((try? decode("{bad json}")) == nil)
    precondition(UsageWindow(usedPercent: 120).remaining == 0)
    precondition(UsageWindow(usedPercent: -10).remaining == 100)
    precondition(UsageWindow(usedPercent: 23.6).remaining == 76)
    precondition(UsageWindow(usedPercent: .nan).remaining == nil)
    precondition(UsageWindow().remaining == nil)
    precondition(UsageWindow(resetsAt: 1_789_834_038_000).resetDate == nil)
    print("PASS  Usage windows, product selection, reset counts and unknown data")
}

func testDates() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    let today = calendar.date(from: DateComponents(year: 2026, month: 9, day: 20, hour: 23, minute: 45))!
    let tomorrow = today.addingTimeInterval(20 * 60)
    let zh = Locale(identifier: "zh_CN")
    let en = Locale(identifier: "en_US_POSIX")
    precondition(UsageDate.reset(today, now: today, calendar: calendar, locale: zh) == "23:45")
    precondition(UsageDate.reset(tomorrow, now: today, calendar: calendar, locale: zh) == "9月21日 00:05")
    precondition(UsageDate.reset(today, now: tomorrow, calendar: calendar, locale: en) == "Sep 20 23:45")
    let snapshot = try decode(MockServer.usage)
    precondition(UsageDate.isFresh(snapshot, now: reference.addingTimeInterval(900)))
    precondition(!UsageDate.isFresh(snapshot, now: reference.addingTimeInterval(901)))
    precondition(!UsageDate.isFresh(snapshot, now: reference.addingTimeInterval(-61)))
    precondition(!UsageDate.isFresh(nil, now: reference))
    print("PASS  Local dates, midnight rollover, clock skew and freshness")
}

func testCacheAndDiscovery() throws {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let cache = directory.appendingPathComponent("usage.json")
    defer { try? manager.removeItem(at: directory) }
    let snapshot = try decode(MockServer.usage)
    try SnapshotCache.write(snapshot, to: cache)
    let raw = try String(contentsOf: cache, encoding: .utf8)
    precondition(!raw.contains("private-fixture"))
    precondition(SnapshotCache.read(from: cache)?.updatedAt == reference)
    var invalid = snapshot
    invalid.resets = -1
    precondition((try? SnapshotCache.write(invalid, to: cache)) == nil)
    precondition(SnapshotCache.read(from: cache)?.resets == 3)
    try JSONEncoder().encode(invalid).write(to: cache)
    precondition(SnapshotCache.read(from: cache) == nil)
    try Data(repeating: 65, count: 16_385).write(to: cache)
    precondition(SnapshotCache.read(from: cache) == nil)

    let cli = directory.appendingPathComponent("codex")
    let env = ["PATH": ".::\(directory.path)"]
    try manager.createSymbolicLink(atPath: cli.path, withDestinationPath: "/bin/echo")
    precondition(CodexClient.executable(environment: env, installedPaths: []) == cli.path)
    precondition(CodexClient.executable(environment: env, installedPaths: ["/bin/sh"]) == "/bin/sh")
    for path in ["./codex", "", cache.path, directory.path] {
        precondition(CodexClient.executable(environment: ["CODEX_USAGE_CLI": path], installedPaths: ["/bin/sh"]) == nil)
    }
    let override = ["CODEX_USAGE_CLI": cli.path]
    precondition(CodexClient.executable(environment: override, installedPaths: ["/bin/sh"]) == cli.path)
    print("PASS  Redacted cache, validation, executable precedence and symlinks")
}

func testProcess() throws {
    let binary = URL(fileURLWithPath: CommandLine.arguments[0]).path
    do {
        _ = try CodexClient.fetch(path: binary + "/does-not-exist")
        fatalError("A missing executable must fail to launch")
    } catch UsageFailure.launch {}

    let snapshot = try CodexClient.fetch(path: binary, timeout: 5, environment: ["FIXTURE": "success"])
    precondition(snapshot.short?.remaining == 72 && snapshot.weekly?.remaining == 45 && snapshot.resets == 3)
    let failures: [(String, UsageFailure)] = [
        ("initialize-error", .rejected), ("read-error", .rejected),
        ("malformed", .incompatible), ("invalid", .incompatible), ("empty", .unavailable),
        ("early-exit", .disconnected), ("broken-pipe", .disconnected), ("oversized", .oversized),
        ("timeout", .timeout), ("inherited-output", .timeout)
    ]
    for (scenario, expected) in failures {
        do {
            _ = try CodexClient.fetch(path: binary, timeout: expected == .timeout ? 0.3 : 5,
                                      environment: ["FIXTURE": scenario])
            fatalError("Unexpected success in \(scenario)")
        } catch let error as UsageFailure {
            precondition(error == expected, "Unexpected error in \(scenario): \(error)")
            precondition(!error.localizedDescription.contains("private-fixture"))
        }
    }
    print("PASS  Offline CLI handshake, framing, failures, SIGPIPE, size limit and bounded reads")
}

try testUsage()
try testDates()
try testCacheAndDiscovery()
try testProcess()

if CommandLine.arguments.dropFirst().elementsEqual(["--live"]) {
    do {
        _ = try CodexClient.fetch()
        print("PASS  Live read returned a valid snapshot")
    } catch {
        fputs("Live read failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}
