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

    static var parameters: NWParameters {
        let tcp = NWParameters.tcp
        tcp.requiredInterfaceType = .loopback
        return tcp
    }

    static func fetch(port: UInt16 = port, completion: @escaping (UsageSnapshot?) -> Void) {
        guard port != 0, let endpoint = NWEndpoint.Port(rawValue: port) else { return completion(nil) }
        let queue = DispatchQueue(label: "com.yan.CodexUsage.snapshot-client")
        let connection = NWConnection(host: host, port: endpoint, using: parameters)
        connection.start(queue: queue)

        // One bounded receive waits for EOF or the first excess byte, even across
        // TCP fragments. Cancellation completes this same receive with an error.
        let limit = maxBytes + 1
        connection.receive(minimumIncompleteLength: limit, maximumLength: limit) { data, _, eof, error in
            connection.cancel()
            completion(eof && error == nil ? data.flatMap(decode) : nil)
        }
        queue.asyncAfter(deadline: .now() + timeout) { [weak connection] in connection?.cancel() }
    }
}
