import Foundation
import Network
import os

private let fixture = UsageSnapshot(
    updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
    short: UsageWindow(usedPercent: 23, windowDurationMins: 300, resetsAt: 1_800_000_000),
    weekly: UsageWindow(usedPercent: 47, windowDurationMins: 10_080, resetsAt: 1_800_001_000),
    resets: 3, plan: .plus
)

private func checkSchema() throws {
    let encoded = Loopback.encode(fixture)!
    precondition(Loopback.decode(encoded)?.short?.remaining == 77)
    precondition(Loopback.decode(Data("garbage".utf8)) == nil)
    let legacy = #"{"version":1,"snapshot":{"updatedAt":700000000,"weekly":{"usedPercent":90,"windowDurationMins":10080}}}"#
    let restored = Loopback.decode(Data(legacy.utf8))
    precondition(restored?.plan == nil && restored?.windows.map(\.remaining) == [10])
    let monthly = UsageWindow(usedPercent: 69, windowDurationMins: 43_200)
    let other = UsageSnapshot(updatedAt: fixture.updatedAt, plan: .enterprise, extra: [monthly])
    let decoded = Loopback.encode(other).flatMap(Loopback.decode)
    precondition(decoded?.plan == .enterprise && decoded?.windows.map(\.windowDurationMins) == [43_200])
    var oversized = fixture
    oversized.extra = [monthly]
    precondition(Loopback.encode(oversized) == nil, "Only two windows fit the response schema")
    var malformed = other
    malformed.extra = [UsageWindow(usedPercent: 50, windowDurationMins: -1)]
    precondition(Loopback.encode(malformed) == nil)
    var invalid = fixture
    invalid.short?.windowDurationMins = 60
    for payload in [Loopback.Payload(version: 999, snapshot: fixture), .init(snapshot: invalid)] {
        let data = try JSONEncoder().encode(payload)
        precondition(Loopback.decode(data) == nil)
    }
    precondition(Loopback.encode(invalid) == nil)
    print("PASS schema, malformed payload, unsupported version and wrong window")
}

private func start(_ server: SnapshotServer, expectConflict: Bool = false) -> UInt16? {
    let ready = DispatchSemaphore(value: 0)
    var port: UInt16?
    server.status = { [weak server] error in
        precondition((error != nil) == expectConflict, error ?? "Port conflict went unnoticed")
        port = server?.boundPort
        ready.signal()
    }
    server.start()
    server.start() // Must be idempotent.
    precondition(ready.wait(timeout: .now() + 5) == .success, "Listener did not settle")
    return port
}

private func checkFetch(_ port: UInt16, _ failure: String, count: Int = 1, matches: @escaping (UsageSnapshot?) -> Bool) {
    let done = DispatchGroup()
    for _ in 0..<count {
        done.enter()
        Loopback.fetch(port: port) { snapshot in
            precondition(matches(snapshot), failure)
            done.leave()
        }
    }
    precondition(done.wait(timeout: .now() + 5) == .success, "Fetch did not complete")
}

private func checkServer() {
    let server = SnapshotServer(port: 0)
    defer { server.stop() }
    guard let port = start(server), port > 0 else { fatalError("No dynamic port") }
    checkFetch(port, "Server must not invent a snapshot") { $0 == nil }
    server.update(fixture)
    let conflict = SnapshotServer(port: port)
    defer { conflict.stop() }
    precondition(start(conflict, expectConflict: true) == nil, "Unexpected port after conflict")
    checkFetch(port, "Unexpected concurrent read", count: 4) { snapshot in
        snapshot?.short?.remaining == 77 && snapshot?.weekly?.remaining == 53 &&
            snapshot?.short?.resetsAt == 1_800_000_000 && snapshot?.resets == 3 && snapshot?.plan == .plus
    }
    server.update(UsageSnapshot(updatedAt: fixture.updatedAt, weekly: fixture.weekly, plan: .pro))
    checkFetch(port, "Plan switch left a phantom five-hour window") {
        $0?.plan == .pro && $0?.windows.map(\.remaining) == [53] && $0?.short == nil
    }
    for resets in [0, -1] {
        var replacement = fixture
        replacement.resets = resets
        server.update(replacement)
    }
    checkFetch(port, "Invalid update displaced last good snapshot") { $0?.resets == 0 }
    server.invalidate()
    checkFetch(port, "A failed sync must not appear as a live read") { $0 == nil }
    server.update(fixture)
    checkFetch(port, "The first good result must restore the widget") { $0?.resets == 3 }
    print("PASS empty host, port conflict, concurrent reads, invalidation and recovery")
}

// Keep the socket open for the timeout case. No connection ever targets an
// unbound port that another application could claim during the test.
private func checkPeer(_ data: Data?, shouldDecode: Bool) throws {
    let queue = DispatchQueue(label: "bridge.tests.peer")
    let ready = DispatchSemaphore(value: 0)
    let parameters = Loopback.parameters
    parameters.requiredLocalEndpoint = .hostPort(host: Loopback.host, port: .any)
    let listener = try NWListener(using: parameters)
    let client = OSAllocatedUnfairLock<NWConnection?>(initialState: nil)
    listener.stateUpdateHandler = { state in
        if case .ready = state { ready.signal() }
        if case .failed(let error) = state { fatalError("Test peer failed: \(error)") }
    }
    listener.newConnectionHandler = { connection in
        client.withLock { $0 = connection }
        connection.start(queue: queue)
        if let data {
            connection.send(content: data, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { _ in })
        }
    }
    listener.start(queue: queue)
    precondition(ready.wait(timeout: .now() + 5) == .success)
    let before = DispatchTime.now()
    checkFetch(listener.port!.rawValue, "Unexpected peer response") { ($0 != nil) == shouldDecode }
    if data == nil {
        precondition(DispatchTime.now() >= before + .milliseconds(1_500), "Idle peer closed unexpectedly")
    }
    listener.cancel()
    client.withLock { $0?.cancel() }
}

try checkSchema()
if CommandLine.arguments.dropFirst() == ["--live"] {
    checkFetch(Loopback.port, "No valid snapshot from running app") { $0 != nil }
    print("PASS running host supplied a valid snapshot")
} else {
    precondition(CommandLine.arguments.count == 1, "Usage: test-bridge.sh [--live]")
    checkServer()
    var padded = Loopback.encode(fixture)!
    padded.append(Data(repeating: 32, count: Loopback.maxBytes - padded.count))
    try checkPeer(padded, shouldDecode: true)
    padded.append(32)
    try checkPeer(padded, shouldDecode: false)
    try checkPeer(nil, shouldDecode: false)
    print("PASS fragmented reads, exact 16 KiB boundary, oversized response and idle timeout")
}
