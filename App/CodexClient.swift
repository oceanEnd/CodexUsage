import Darwin
import Foundation

// Only show these local messages. CLI errors and stderr can contain account data or paths.
enum UsageFailure: String, LocalizedError {
    case missingCLI = "Codex CLI not found. Check the installation or CODEX_USAGE_CLI."
    case launch = "Could not start Codex CLI."
    case timeout = "Codex CLI timed out. Try again."
    case disconnected = "Codex CLI disconnected before replying."
    case oversized = "Codex CLI returned too much data."
    case incompatible = "Unexpected reply. Check the Codex CLI version."
    case rejected = "Could not read usage. Check your ChatGPT sign-in and network."
    case unavailable = "Codex reported no supported usage windows or reset count."

    var errorDescription: String? { NSLocalizedString(rawValue, comment: "") }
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

    // Synchronous, called off the main actor. Tests supply an offline executable.
    static func fetch(path: String? = executable(), timeout: TimeInterval = 30,
                      environment: [String: String]? = nil) throws -> UsageSnapshot {
        guard let path else { throw UsageFailure.missingCLI }
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["app-server", "--listen", "stdio://"]
        if let environment { process.environment = environment }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        // Suppress SIGPIPE only for this pipe if the subprocess exits mid-handshake.
        let writer = input.fileHandleForWriting, reader = output.fileHandleForReading
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw UsageFailure.launch }
        var replies = ReplyStream(descriptor: reader.fileDescriptor, deadline: .now() + timeout)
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
            do { try writer.write(contentsOf: JSONSerialization.data(withJSONObject: message) + [10]) }
            catch { throw UsageFailure.disconnected }
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let client = ["name": "codex_usage", "version": version]
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": client]])
        _ = try replies.next(id: 1)
        try send(["method": "initialized"])
        // Request the count without triggering the separate credit detail lookup.
        try send(["id": 2, "method": "account/rateLimits/read", "params": ["excludeResetCreditDetails": true]])
        guard var snapshot = try replies.next(id: 2).usage?.snapshot() else {
            throw UsageFailure.unavailable
        }
        // A signed-in account can have a plan but no current window. Try a
        // read-only lookup before rejecting an empty result, within the original budget.
        if snapshot.plan == nil {
            replies.deadline = min(replies.deadline, .now() + 2)
            do {
                try send(["id": 3, "method": "account/read", "params": ["refreshToken": false]])
                snapshot.plan = try replies.next(id: 3).plan
            } catch {
                // A rejected or unsupported account read must not discard valid usage.
            }
        }
        guard snapshot.isValid() else { throw UsageFailure.unavailable }
        return snapshot
    }
}

private struct Reply: Decodable {
    private enum Key: CodingKey { case id, method, result, error, account, type, planType }
    var id: Int?
    var rejected = false
    var usage: UsageResponse?
    var plan: UsagePlan?

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        // Notifications and requests from the server may share our numeric IDs.
        guard !fields.contains(.method) else { return }
        id = try? fields.decode(Int.self, forKey: .id)
        if fields.contains(.error), try !fields.decodeNil(forKey: .error) {
            rejected = true
        } else if id == 1 {
            _ = try fields.nestedContainer(keyedBy: Key.self, forKey: .result)
        } else if id == 2 {
            usage = try fields.decode(UsageResponse.self, forKey: .result)
        } else if id == 3,
                  let result = try? fields.nestedContainer(keyedBy: Key.self, forKey: .result),
                  let account = try? result.nestedContainer(keyedBy: Key.self, forKey: .account),
                  (try? account.decode(String.self, forKey: .type)) == "chatgpt" {
            plan = UsagePlan(reported: try? account.decode(String.self, forKey: .planType))
        }
    }
}

// One monotonic deadline and byte budget cover every message in the exchange.
// Killing a child alone cannot unblock a read when a descendant holds stdout.
private struct ReplyStream {
    let descriptor: Int32
    var deadline: DispatchTime
    var buffer = Data()
    var remaining = 8 * 1024 * 1024
    var chunk = [UInt8](repeating: 0, count: 16 * 1024)

    mutating func next(id: Int) throws -> Reply {
        var scanned = 0
        while true {
            let now = DispatchTime.now()
            guard now < deadline else { throw UsageFailure.timeout }
            if let end = buffer.dropFirst(scanned).firstIndex(of: 10) {
                let line = buffer.prefix(upTo: end)
                buffer = buffer[(end + 1)...]
                scanned = 0
                if line.isEmpty || line.elementsEqual([13]) { continue }
                guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else {
                    throw UsageFailure.incompatible
                }
                guard reply.id == id else { continue }
                if reply.rejected { throw UsageFailure.rejected }
                return reply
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
