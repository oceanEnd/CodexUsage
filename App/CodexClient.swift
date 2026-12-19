import Darwin
import Foundation

// Errors are safe to display verbatim. The server's error text, stderr and
// malformed responses can contain account data and local filesystem paths.
enum UsageFailure: LocalizedError {
    case missingCLI, launch, timeout, disconnected, oversized, incompatible, rejected, unavailable

    var errorDescription: String? {
        switch self {
        case .missingCLI:
            return NSLocalizedString("Codex CLI not found. Check the installation or CODEX_USAGE_CLI.", comment: "")
        case .launch:
            return NSLocalizedString("Could not start Codex CLI.", comment: "")
        case .timeout:
            return NSLocalizedString("Codex CLI timed out. Try again.", comment: "")
        case .disconnected:
            return NSLocalizedString("Codex CLI disconnected before replying.", comment: "")
        case .oversized:
            return NSLocalizedString("Codex CLI returned too much data.", comment: "")
        case .incompatible:
            return NSLocalizedString("Unexpected reply. Check the Codex CLI version.", comment: "")
        case .rejected:
            return NSLocalizedString("Could not read usage. Check your ChatGPT sign-in and network.", comment: "")
        case .unavailable:
            return NSLocalizedString("Codex reported no supported usage windows or reset count.", comment: "")
        }
    }
}

enum CodexClient {
    // Finder-launched apps often lack the terminal's PATH.
    private static let standardPaths = ["ChatGPT", "Codex"].flatMap { app in
        let root = "/Applications/\(app).app/Contents/Resources"
        return ["\(root)/codex-cli/CodexCLI.app/Contents/MacOS/codex", "\(root)/codex"]
    } + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]

    static func executable(environment: [String: String] = ProcessInfo.processInfo.environment,
                           installedPaths: [String] = standardPaths) -> String? {
        let search = (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/codex" }
        // An explicit override must never silently launch another installation.
        let candidates = environment["CODEX_USAGE_CLI"].map { [$0] } ?? (installedPaths + search)
        return candidates.first { path in
            guard path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else { return false }
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    static func fetch() throws -> UsageSnapshot {
        guard let path = executable() else { throw UsageFailure.missingCLI }
        return try fetch(path: path)
    }

    // Synchronous, called off the main actor. Tests supply an offline executable.
    static func fetch(path: String, timeout: TimeInterval = 30,
                      environment: [String: String]? = nil) throws -> UsageSnapshot {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["app-server", "--listen", "stdio://"]
        if let environment { process.environment = environment }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        // Suppress SIGPIPE only for this pipe if the subprocess exits mid-handshake.
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw UsageFailure.launch }
        let deadline = DispatchTime.now() + timeout
        do { try process.run() } catch { throw UsageFailure.launch }
        defer {
            try? writer.close()
            try? reader.close()
            // EOF normally ends app-server. Bound cleanup if it ignores EOF, too.
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }

        func send(_ message: [String: Any]) throws {
            do {
                var data = try JSONSerialization.data(withJSONObject: message)
                data.append(10)
                try writer.write(contentsOf: data)
            } catch { throw UsageFailure.disconnected }
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let client = ["name": "codex_usage", "version": version]
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": client]])
        var stream = ReplyStream(descriptor: reader.fileDescriptor, deadline: deadline)
        var initialized = false
        while true {
            switch try stream.next() {
            case .initialized where !initialized:
                initialized = true
                try send(["method": "initialized"])
                // Request the count without triggering the separate credit detail lookup.
                try send(["id": 2, "method": "account/rateLimits/read",
                          "params": ["excludeResetCreditDetails": true]])
            case .usage(let response) where initialized:
                let snapshot = response.snapshot()
                guard snapshot.isValid() else { throw UsageFailure.unavailable }
                return snapshot
            case .failure(let id) where id == (initialized ? 2 : 1):
                throw UsageFailure.rejected
            default:
                continue
            }
        }
    }
}

private enum Reply: Decodable {
    case initialized, usage(UsageResponse), failure(Int), unrelated

    private enum CodingKeys: String, CodingKey { case id, method, result, error }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        // Notifications and requests from the server may share our numeric IDs.
        guard !fields.contains(.method), let id = try? fields.decode(Int.self, forKey: .id),
              id == 1 || id == 2 else {
            self = .unrelated
            return
        }
        if fields.contains(.error), try !fields.decodeNil(forKey: .error) {
            self = .failure(id)
        } else if id == 1 {
            _ = try fields.nestedContainer(keyedBy: CodingKeys.self, forKey: .result)
            self = .initialized
        } else {
            self = .usage(try fields.decode(UsageResponse.self, forKey: .result))
        }
    }
}

// One monotonic deadline and byte budget cover every message in the exchange.
// Killing a child alone cannot unblock a read when a descendant holds stdout.
private struct ReplyStream {
    let descriptor: Int32
    let deadline: DispatchTime
    private var buffer = Data()
    private var remaining = 8 * 1024 * 1024
    private var chunk = [UInt8](repeating: 0, count: 16 * 1024)

    init(descriptor: Int32, deadline: DispatchTime) {
        self.descriptor = descriptor
        self.deadline = deadline
    }

    mutating func next() throws -> Reply {
        var scanned = 0
        while true {
            let now = DispatchTime.now()
            guard now < deadline else { throw UsageFailure.timeout }
            if let end = buffer[(buffer.startIndex + scanned)...].firstIndex(of: 10) {
                let line = buffer.prefix(upTo: end)
                buffer = buffer[(end + 1)...]
                scanned = 0
                if line.isEmpty || line.elementsEqual([13]) { continue }
                do { return try JSONDecoder().decode(Reply.self, from: line) }
                catch { throw UsageFailure.incompatible }
            }
            scanned = buffer.count

            let nanoseconds = deadline.uptimeNanoseconds - now.uptimeNanoseconds
            let milliseconds = Int32(clamping: nanoseconds / 1_000_000 + 1)
            var fd = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let result = poll(&fd, 1, milliseconds)
            if result == 0 { throw UsageFailure.timeout }
            if result < 0 && errno == EINTR { continue }
            guard result > 0 else { throw UsageFailure.disconnected }

            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw UsageFailure.disconnected }
            remaining -= count
            guard remaining >= 0 else { throw UsageFailure.oversized }
            buffer.append(contentsOf: chunk.prefix(count))
        }
    }
}
