import Foundation
import Network

// A single read-only quota snapshot, framed by EOF. Any local process can connect.
enum Loopback {
    static let host = NWEndpoint.Host.ipv4(.loopback)
    static let port: UInt16 = 51879
    static let maxBytes = 16_384
    static let timeout: DispatchTimeInterval = .seconds(2)

    struct Payload: Codable {
        var version = 1
        var snapshot: UsageSnapshot
    }

    static func encode(_ snapshot: UsageSnapshot) -> Data? {
        guard snapshot.isValid(),
              let data = try? JSONEncoder().encode(Payload(snapshot: snapshot)),
              data.count <= maxBytes else { return nil }
        return data
    }

    static func decode(_ data: Data) -> UsageSnapshot? {
        guard data.count <= maxBytes,
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == 1, payload.snapshot.isValid() else { return nil }
        return payload.snapshot
    }

    static func fetch(port: UInt16 = port, completion: @escaping (UsageSnapshot?) -> Void) {
        guard port != 0, let endpoint = NWEndpoint.Port(rawValue: port) else {
            completion(nil)
            return
        }
        SnapshotRequest(port: endpoint, completion: completion).start()
    }
}

private final class SnapshotRequest {
    private let queue = DispatchQueue(label: "com.yan.CodexUsage.snapshot-client")
    private let connection: NWConnection
    private var data = Data()
    private var completion: ((UsageSnapshot?) -> Void)?

    init(port: NWEndpoint.Port, completion: @escaping (UsageSnapshot?) -> Void) {
        self.completion = completion
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        connection = NWConnection(host: Loopback.host, port: port, using: parameters)
    }

    func start() {
        // The state handler retains the request until finish clears it.
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .ready: receive()
            case .failed, .cancelled: finish(nil)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Loopback.timeout) { [weak self] in self?.finish(nil) }
    }

    private func receive() {
        // Read at most one byte past the limit, including for a fragmented stream.
        let size = min(4_096, Loopback.maxBytes - data.count + 1)
        connection.receive(minimumIncompleteLength: 1, maximumLength: size) { [weak self] chunk, _, complete, error in
            guard let self, self.completion != nil else { return }
            if let chunk { self.data.append(chunk) }
            guard self.data.count <= Loopback.maxBytes, error == nil else {
                self.finish(nil)
                return
            }
            if complete { self.finish(Loopback.decode(self.data)) } else { self.receive() }
        }
    }

    private func finish(_ snapshot: UsageSnapshot?) {
        guard let completion else { return }
        self.completion = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        completion(snapshot)
    }
}
