import Foundation
import Network

final class SnapshotServer {
    private let queue = DispatchQueue(label: "com.yan.CodexUsage.snapshot-server")
    private var listener: NWListener?
    private var payload: Data?
    private var connections: [UUID: NWConnection] = [:]
    private let port: UInt16

    init(port: UInt16 = Loopback.port) { self.port = port }

    // Configure before start. The callback and boundPort are both on the server queue.
    var status: ((String?) -> Void)?
    var boundPort: UInt16? { listener?.port?.rawValue }

    func update(_ snapshot: UsageSnapshot) {
        guard let encoded = Loopback.encode(snapshot) else { return }
        queue.async { self.payload = encoded }
    }

    // A successful TCP read means a live CLI result. The widget owns the
    // fallback cache and must label it even if the last success was recent.
    func invalidate() {
        queue.async { self.payload = nil }
    }

    func start() {
        queue.async { [self] in
            guard listener == nil, let endpoint = NWEndpoint.Port(rawValue: port) else { return }
            let parameters = Loopback.parameters
            parameters.requiredLocalEndpoint = .hostPort(host: Loopback.host, port: endpoint)
            guard let current = try? NWListener(using: parameters) else { return reportFailure() }
            listener = current
            current.stateUpdateHandler = { [weak self, weak current] state in
                guard let self, let current, self.listener === current else { return }
                switch state {
                case .ready: self.status?(nil)
                case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)):
                    let format = NSLocalizedString("Cannot listen on port %d. Quit any other copy of CodexUsage and refresh.", comment: "")
                    self.reportFailure(String(format: format, Int32(self.port)))
                case .failed: self.reportFailure()
                default: break
                }
            }
            current.newConnectionHandler = { [weak self, weak current] connection in
                guard let self, let current, self.listener === current,
                      self.connections.count < 8, let payload = self.payload else { return connection.cancel() }
                self.send(payload, to: connection)
            }
            current.start(queue: queue)
        }
    }

    private func reportFailure(_ message: String? = nil) {
        listener?.cancel()
        listener = nil
        status?(message ?? NSLocalizedString("Cannot start the widget connection. Refresh to try again.", comment: ""))
    }

    func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            for id in self.connections.keys { self.finish(id) }
        }
    }

    private func send(_ payload: Data, to connection: NWConnection) {
        let id = UUID()
        connections[id] = connection
        connection.start(queue: queue)
        // Network queues a send until the connection is ready.
        connection.send(content: payload, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { [weak self] _ in self?.finish(id) })
        queue.asyncAfter(deadline: .now() + Loopback.timeout) { [weak self] in self?.finish(id) }
    }

    private func finish(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
    }
}
