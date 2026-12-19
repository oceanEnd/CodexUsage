import Foundation
import Network

private let fixture = UsageSnapshot(
    updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
    short: UsageWindow(usedPercent: 23, windowDurationMins: 300, resetsAt: 1_800_000_000),
    weekly: UsageWindow(usedPercent: 47, windowDurationMins: 10_080, resetsAt: 1_800_001_000),
    resets: 3
)

private func checkSchema() throws {
    let encoded = Loopback.encode(fixture)!
    precondition(Loopback.decode(encoded)?.short?.remaining == 77)
    precondition(Loopback.decode(Data("garbage".utf8)) == nil)
    var invalid = Loopback.Payload(snapshot: fixture)
    invalid.version = 999
    let wrongVersion = try JSONEncoder().encode(invalid)
    precondition(Loopback.decode(wrongVersion) == nil)
    invalid = Loopback.Payload(snapshot: fixture)
    invalid.snapshot.short?.windowDurationMins = 60
    let wrongWindow = try JSONEncoder().encode(invalid)
    precondition(Loopback.decode(wrongWindow) == nil)
    precondition(Loopback.encode(invalid.snapshot) == nil)
    print("PASS schema, malformed payload, unsupported version and wrong window")
}

private func start(_ server: SnapshotServer, expectConflict: Bool = false) -> UInt16 {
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
    if expectConflict { return 0 }
    guard let port, port > 0 else { fatalError("No dynamic port") }
    return port
}

private func fetch(_ port: UInt16) -> UsageSnapshot? {
    let done = DispatchSemaphore(value: 0)
    var result: UsageSnapshot?
    Loopback.fetch(port: port) { snapshot in
        result = snapshot
        done.signal()
    }
    precondition(done.wait(timeout: .now() + 5) == .success, "Fetch did not complete")
    return result
}

private func checkServer() {
    let server = SnapshotServer(port: 0)
    defer { server.stop() }
    let port = start(server)
    precondition(fetch(port) == nil, "Server must not invent a snapshot")
    server.update(fixture)
    let conflict = SnapshotServer(port: port)
    defer { conflict.stop() }
    _ = start(conflict, expectConflict: true)
    let done = DispatchGroup()
    for _ in 0..<4 {
        done.enter()
        Loopback.fetch(port: port) { snapshot in
            precondition(snapshot?.short?.remaining == 77 && snapshot?.weekly?.remaining == 53)
            precondition(snapshot?.short?.resetsAt == 1_800_000_000 && snapshot?.resets == 3)
            done.leave()
        }
    }
    precondition(done.wait(timeout: .now() + 5) == .success, "Concurrent reads stalled")
    var replacement = fixture
    replacement.resets = 0
    server.update(replacement)
    replacement.resets = -1
    server.update(replacement)
    precondition(fetch(port)?.resets == 0, "Invalid update displaced last good snapshot")
    server.invalidate()
    precondition(fetch(port) == nil, "A failed sync must not appear as a live read")
    server.update(fixture)
    precondition(fetch(port)?.resets == 3, "The first good result must restore the widget")
    print("PASS empty host, port conflict, concurrent reads, invalidation and recovery")
}

// Keep the socket open for the timeout case. No connection ever targets an
// unbound port that another application could claim during the test.
private func checkPeer(_ data: Data?, shouldDecode: Bool) throws {
    let queue = DispatchQueue(label: "bridge.tests.peer")
    let ready = DispatchSemaphore(value: 0)
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    parameters.requiredLocalEndpoint = .hostPort(host: Loopback.host, port: .any)
    let listener = try NWListener(using: parameters)
    var client: NWConnection?
    listener.stateUpdateHandler = { state in
        switch state {
        case .ready: ready.signal()
        case .failed(let error): fatalError("Test peer failed: \(error)")
        default: break
        }
    }
    listener.newConnectionHandler = { connection in
        client = connection
        connection.start(queue: queue)
        if let data {
            connection.send(content: data, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { _ in })
        }
    }
    listener.start(queue: queue)
    defer { queue.sync { client?.cancel(); listener.cancel() } }
    precondition(ready.wait(timeout: .now() + 5) == .success)
    let before = DispatchTime.now()
    let result = fetch(listener.port!.rawValue)
    precondition((result != nil) == shouldDecode)
    if data == nil {
        precondition(DispatchTime.now() >= before + .milliseconds(1_500), "Idle peer closed unexpectedly")
    }
}

try checkSchema()
if CommandLine.arguments.dropFirst() == ["--live"] {
    precondition(fetch(Loopback.port) != nil, "No valid snapshot from running app")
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
