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
        queue.async { self.startOnQueue() }
    }

    private func startOnQueue() {
        guard listener == nil, let endpoint = NWEndpoint.Port(rawValue: port) else { return }
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: Loopback.host, port: endpoint)
        do {
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready: self.status?(nil)
                case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)):
                    let format = NSLocalizedString("Cannot listen on port %d. Quit any other copy of CodexUsage and refresh.", comment: "")
                    self.reportFailure(String(format: format, Int32(self.port)))
                case .failed:
                    self.reportFailure()
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, let listener, self.listener === listener else {
                    connection.cancel()
                    return
                }
                self.accept(connection)
            }
            listener.start(queue: queue)
        } catch {
            reportFailure()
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

    private func accept(_ connection: NWConnection) {
        guard connections.count < 8, let payload else {
            connection.cancel()
            return
        }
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
