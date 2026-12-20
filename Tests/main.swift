import Foundation

if CommandLine.arguments.dropFirst().first == "app-server" {
    try MockServer.run(ProcessInfo.processInfo.environment["FIXTURE"] ?? "")
    exit(0)
}

let reference = Date(timeIntervalSince1970: 1_700_000_000)

func decode(_ json: String) throws -> UsageSnapshot {
    try JSONDecoder().decode(UsageResponse.self, from: Data(json.utf8)).snapshot(now: reference)
}

func testUsage(_ swapped: UsageSnapshot) throws {
    precondition(swapped.short?.remaining == 72 && swapped.weekly?.remaining == 45)
    precondition(swapped.windows.map(\.remaining) == [72, 45])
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
    let unrelated = try decode(#"{"rateLimits":\#(legacy),"rateLimitsByLimitId":{"other":\#(legacy)}}"#)
    precondition(unrelated.short == nil && !unrelated.isValid(now: reference))
    for limits in [
        #"{"limitId":"other","primary":{"usedPercent":10,"windowDurationMins":300}}"#,
        #"{"primary":{"usedPercent":10},"secondary":{"usedPercent":90,"windowDurationMins":60}}"#
    ] {
        let unknown = try decode(#"{"rateLimits":\#(limits)}"#)
        precondition(unknown.short == nil && unknown.weekly == nil, limits)
    }
    let onlyReset = try decode(#"{"rateLimitResetCredits":{"availableCount":0}}"#)
    precondition(onlyReset.isValid(now: reference) && onlyReset.resets == 0)
    let missing = try decode("{}")
    precondition(!missing.isValid(now: reference))
    precondition((try? decode("{bad json}")) == nil)
    let percentages: [(Double?, Int?)] = [(120, 0), (-10, 100), (23.6, 76), (.nan, nil), (nil, nil)]
    for (used, remaining) in percentages {
        precondition(UsageWindow(usedPercent: used).remaining == remaining, "Used \(String(describing: used))")
    }
    precondition(UsageWindow(resetsAt: 1_789_834_038_000).resetDate == nil)
    print("PASS  Usage windows, product selection, reset counts and unknown data")
}

func testPlans() throws {
    // The same one-window result should render on any plan, even a future tier.
    let tiers: [(String, UsagePlan?)] = [
        ("free", .free), ("go", .go), ("plus", .plus), ("pro", .pro), ("promax", .pro),
        ("prolite", .pro), ("team", .team), ("business", .business), ("edu", .edu),
        ("enterprise", .enterprise), ("unknown", nil), ("private-fixture-plan", nil)
    ]
    let week = #"{"usedPercent":40,"windowDurationMins":10080}"#
    for (raw, plan) in tiers {
        let single = try decode(#"{"rateLimits":{"planType":"\#(raw)","primary":\#(week)}}"#)
        precondition(single.plan == plan && single.isValid(now: reference), raw)
        precondition(single.windows.count == 1 && single.weekly?.remaining == 60 && single.short == nil)
        let encoded = String(decoding: try JSONEncoder().encode(single), as: UTF8.self)
        precondition(!encoded.contains("private-fixture") && !encoded.contains("promax") && !encoded.contains("prolite"))
    }

    let dual = try decode("""
    {"rateLimits":{"planType":"go"},"rateLimitsByLimitId":{"codex":{
      "planType":"plus","primary":\(week),"secondary":{"usedPercent":10,"windowDurationMins":300}
    }}}
    """)
    precondition(dual.plan == .plus && dual.windows.map(\.remaining) == [90, 60])
    let thirtyDays = try decode(#"{"rateLimits":{"secondary":{"usedPercent":100,"windowDurationMins":43200}}}"#)
    precondition(thirtyDays.isValid(now: reference) && thirtyDays.windows.map(\.windowDurationMins) == [43_200])
    precondition(thirtyDays.windows.first?.remaining == 0 && thirtyDays.short == nil && thirtyDays.weekly == nil)
    let unspecified = try decode(#"{"rateLimits":{"primary":{"usedPercent":0},"secondary":\#(week)}}"#)
    precondition(unspecified.windows.map(\.windowDurationMins) == [10_080, nil])
    let duplicate = try decode(#"{"rateLimits":{"primary":\#(week),"secondary":\#(week)}}"#)
    precondition(duplicate.windows.count == 1)
    let planOnly = try decode(#"{"rateLimits":{"planType":"free","primary":null,"secondary":null}}"#)
    precondition(planOnly.isValid(now: reference) && planOnly.plan == .free && planOnly.windows.isEmpty)
    print("PASS  Plan families, weekly, dual, 30-day, unknown, duplicate and absent windows")
}

func testDates(_ snapshot: UsageSnapshot) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    let today = calendar.date(from: DateComponents(year: 2026, month: 9, day: 20, hour: 23, minute: 45))!
    let tomorrow = today.addingTimeInterval(20 * 60)
    let zh = Locale(identifier: "zh_CN")
    let en = Locale(identifier: "en_US_POSIX")
    precondition(UsageDate.reset(today, now: today, calendar: calendar, locale: zh) == "23:45")
    precondition(UsageDate.reset(tomorrow, now: today, calendar: calendar, locale: zh) == "9月21日 00:05")
    precondition(UsageDate.reset(today, now: tomorrow, calendar: calendar, locale: en) == "Sep 20 23:45")
    for (age, fresh) in [(900.0, true), (901, false), (-61, false)] {
        precondition(UsageDate.isFresh(snapshot, now: reference.addingTimeInterval(age)) == fresh, "Age \(age)")
    }
    precondition(!UsageDate.isFresh(nil, now: reference))
    print("PASS  Local dates, midnight rollover, clock skew and freshness")
}

func testCacheAndDiscovery(_ snapshot: UsageSnapshot) throws {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let cache = directory.appendingPathComponent("usage.json")
    defer { try? manager.removeItem(at: directory) }
    try SnapshotCache.write(snapshot, to: cache)
    let raw = try String(contentsOf: cache, encoding: .utf8)
    precondition(!raw.contains("private-fixture"))
    precondition(SnapshotCache.read(from: cache)?.updatedAt == reference)
    var invalid = snapshot
    invalid.resets = -1
    precondition((try? SnapshotCache.write(invalid, to: cache)) == nil)
    precondition(SnapshotCache.read(from: cache)?.resets == 3)
    for corrupt in [try JSONEncoder().encode(invalid), Data(repeating: 65, count: 16_385)] {
        try corrupt.write(to: cache)
        precondition(SnapshotCache.read(from: cache) == nil)
    }
    // A pre-upgrade cache has neither plan nor extra fields.
    let legacy = #"{"updatedAt":700000000,"weekly":{"usedPercent":15,"windowDurationMins":10080}}"#
    try Data(legacy.utf8).write(to: cache)
    let restored = SnapshotCache.read(from: cache)
    precondition(restored?.plan == nil && restored?.windows.map(\.remaining) == [85])

    let cli = directory.appendingPathComponent("codex")
    let env = ["PATH": ".::\(directory.path)"]
    try manager.createSymbolicLink(atPath: cli.path, withDestinationPath: "/bin/echo")
    precondition(CodexClient.executable(environment: env, installedPaths: []) == cli.path)
    precondition(CodexClient.executable(environment: env, installedPaths: ["/bin/sh"]) == "/bin/sh")
    for path in ["./codex", "", cache.path, directory.path, cli.path] {
        let override = ["CODEX_USAGE_CLI": path]
        let match = CodexClient.executable(environment: override, installedPaths: ["/bin/sh"])
        precondition(match == (path == cli.path ? cli.path : nil))
    }
    print("PASS  Redacted cache, validation, executable precedence and symlinks")
}

func testProcess() throws {
    let binary = URL(fileURLWithPath: CommandLine.arguments[0]).path
    let scenarios: [(String, UsageFailure?)] = [
        ("missing-executable", .launch), ("success", nil), ("direct", nil), ("account", nil),
        ("api-key", nil), ("no-windows", nil), ("account-error", nil), ("account-timeout", nil),
        ("initialize-error", .rejected), ("read-error", .rejected),
        ("malformed", .incompatible), ("invalid", .incompatible), ("empty", .unavailable),
        ("early-exit", .disconnected), ("broken-pipe", .disconnected), ("oversized", .oversized),
        ("timeout", .timeout), ("inherited-output", .timeout)
    ]
    for (scenario, expected) in scenarios {
        let path = scenario == "missing-executable" ? binary + "/does-not-exist" : binary
        do {
            let started = DispatchTime.now()
            let snapshot = try CodexClient.fetch(path: path, timeout: expected == .timeout ? 0.3 : 5,
                                                 environment: ["FIXTURE": scenario])
            precondition(expected == nil, "Unexpected success in \(scenario)")
            if scenario == "no-windows" {
                precondition(snapshot.plan == .free && snapshot.windows.isEmpty)
                continue
            }
            precondition(snapshot.short?.remaining == 72 && snapshot.weekly?.remaining == 45 && snapshot.resets == 3)
            let expectedPlans: [String: UsagePlan] = ["account": .pro, "direct": .plus]
            precondition(snapshot.plan == expectedPlans[scenario], scenario)
            let encoded = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
            precondition(!encoded.contains("private-fixture") && !encoded.contains("promax"))
            if scenario == "account-timeout" {
                precondition(DispatchTime.now() < started + .seconds(4), "Optional plan lookup held up usage")
            }
        } catch let error as UsageFailure {
            precondition(error == expected, "Unexpected error in \(scenario): \(error)")
            precondition(!error.localizedDescription.contains("private-fixture"))
        }
    }
    print("PASS  Offline CLI handshake, framing, failures, SIGPIPE, size limit and bounded reads")
}

let fixture = try decode(MockServer.usage)
try testUsage(fixture)
try testPlans()
testDates(fixture)
try testCacheAndDiscovery(fixture)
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
