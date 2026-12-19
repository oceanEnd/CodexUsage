import Foundation

// Run the test binary itself as a stdio app-server. No CLI or account is needed.
enum MockServer {
    static let usage = """
    {
      "accountId":"private-fixture-account",
      "rateLimits":{"primary":{"usedPercent":99,"windowDurationMins":300}},
      "rateLimitsByLimitId":{
        "other":{"primary":"unrelated-schema"},
        "codex":{
          "limitId":"codex",
          "credits":{"balance":"private-fixture-balance","hasCredits":true,"unlimited":false},
          "primary":{"usedPercent":55,"windowDurationMins":10080,"resetsAt":null},
          "secondary":{"usedPercent":28,"windowDurationMins":300,"resetsAt":1789834038}
        }
      },
      "rateLimitResetCredits":{"availableCount":3,"credits":[{"id":"private-fixture-credit"}]}
    }
    """.replacingOccurrences(of: "\n", with: "")

    private static func receive(_ method: String, id: Int? = nil) -> [String: Any] {
        guard let line = readLine(),
              let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              object["method"] as? String == method, object["id"] as? Int == id else { exit(2) }
        return object["params"] as? [String: Any] ?? [:]
    }

    private static func send(_ text: String) {
        FileHandle.standardOutput.write(Data(text.utf8))
    }

    static func run(_ scenario: String) throws {
        guard CommandLine.arguments.dropFirst() == ["app-server", "--listen", "stdio://"] else { exit(2) }
        let params = receive("initialize", id: 1)
        guard let info = params["clientInfo"] as? [String: Any],
              info["name"] as? String == "codex_usage",
              let version = info["version"] as? String, !version.isEmpty else { exit(2) }
        switch scenario {
        case "early-exit":
            return
        case "initialize-error":
            send("{\"id\":1,\"error\":{\"message\":\"private-fixture-error\"}}\n")
            return
        case "broken-pipe":
            try FileHandle.standardInput.close()
            send("{\"id\":1,\"result\":{}}\n")
            Thread.sleep(forTimeInterval: 0.2)
            return
        case "inherited-output":
            // Our child keeps stdout open even after the server process exits.
            let holder = Process()
            holder.executableURL = URL(fileURLWithPath: "/bin/sleep")
            holder.arguments = ["2"]
            holder.standardOutput = FileHandle.standardOutput
            try holder.run()
            return
        case "timeout":
            Thread.sleep(forTimeInterval: 2)
            return
        case "oversized":
            let block = Data(repeating: 65, count: 16 * 1024)
            for _ in 0...512 { FileHandle.standardOutput.write(block) }
            return
        default:
            break
        }

        // Interleaved notifications, an inbound request with our ID, a
        // premature response, CRLF and a reply split across two writes.
        send("\n{\"method\":\"notice\"}\n{\"id\":1,\"method\":\"other\"}\n")
        send("{\"id\":2,\"result\":{}}\r\n{\"id\":1,\"res")
        Thread.sleep(forTimeInterval: 0.01)
        send("ult\":{\"userAgent\":\"fixture\"}}\n")
        _ = receive("initialized")
        let read = receive("account/rateLimits/read", id: 2)
        guard read.count == 1, read["excludeResetCreditDetails"] as? Bool == true else { exit(2) }
        send("{\"id\":1,\"result\":{}}\n{\"id\":\"unknown\",\"result\":{}}\n")
        FileHandle.standardError.write(Data("private-fixture-log".utf8))
        switch scenario {
        case "success":
            send("{\"id\":2,\"result\":\(usage)}\n")
        case "read-error":
            send("{\"id\":2,\"error\":{\"code\":-1,\"message\":\"private-fixture-error\"}}\n")
        case "empty":
            send("{\"id\":2,\"result\":{\"rateLimits\":{}}}\n")
        case "invalid":
            send("{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":false}}}\n")
        case "malformed":
            send("private-fixture-invalid-json\n")
        default:
            exit(2)
        }
    }
}
