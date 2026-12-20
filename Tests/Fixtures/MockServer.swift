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

    private static func send(_ lines: String..., separator: String = "\n", terminator: String = "\n") {
        FileHandle.standardOutput.write(Data((lines.joined(separator: separator) + terminator).utf8))
    }

    static func run(_ scenario: String) throws {
        guard CommandLine.arguments.dropFirst() == ["app-server", "--listen", "stdio://"] else { exit(2) }
        let params = receive("initialize", id: 1)
        guard let info = params["clientInfo"] as? [String: Any],
              info["name"] as? String == "codex_usage",
              let version = info["version"] as? String, !version.isEmpty else { exit(2) }
        switch scenario {
        case "early-exit": return
        case "timeout": return Thread.sleep(forTimeInterval: 2)
        case "initialize-error":
            return send(#"{"id":1,"error":{"message":"private-fixture-error"}}"#)
        case "broken-pipe":
            try FileHandle.standardInput.close()
            send(#"{"id":1,"result":{}}"#)
            return Thread.sleep(forTimeInterval: 0.2)
        case "inherited-output":
            // Our child keeps stdout open even after the server process exits.
            _ = try Process.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["2"])
            return
        case "oversized":
            let block = Data(repeating: 65, count: 16 * 1024)
            for _ in 0...512 { FileHandle.standardOutput.write(block) }
            return
        default: break
        }

        // Interleaved notifications, an inbound request with our ID, a
        // premature response, CRLF and a reply split across two writes.
        send("", #"{"method":"notice"}"#, #"{"id":1,"method":"other"}"#)
        send(#"{"id":2,"result":{}}"#, #"{"id":1,"res"#, separator: "\r\n", terminator: "")
        Thread.sleep(forTimeInterval: 0.01)
        send(#"ult":{"userAgent":"fixture"}}"#)
        _ = receive("initialized")
        let read = receive("account/rateLimits/read", id: 2)
        guard read.count == 1, read["excludeResetCreditDetails"] as? Bool == true else { exit(2) }
        send(#"{"id":1,"result":{}}"#, #"{"id":"unknown","result":{}}"#)
        FileHandle.standardError.write(Data("private-fixture-log".utf8))
        switch scenario {
        case "success": send(#"{"id":2,"result":\#(usage)}"#)
        case "direct":
            let plus = usage.replacingOccurrences(of: #""limitId":"codex""#, with: #""limitId":"codex","planType":"plus""#)
            send(#"{"id":2,"result":\#(plus)}"#)
            // A direct plan should not be overwritten by an unnecessary account read.
            if readLine() != nil { send(#"{"id":3,"result":{"account":{"type":"chatgpt","planType":"free"}}}"#) }
        case "account", "account-error", "account-timeout", "api-key", "no-windows":
            let rates = scenario == "no-windows" ? #"{"rateLimits":{}}"# : usage
            send(#"{"id":2,"result":\#(rates)}"#)
            let request = receive("account/read", id: 3)
            guard request.count == 1, request["refreshToken"] as? Bool == false else { exit(2) }
            if scenario == "account-timeout" { return Thread.sleep(forTimeInterval: 6) }
            if scenario == "account-error" { return send(#"{"id":3,"error":{"code":-32601}}"#) }
            if scenario == "no-windows" {
                return send(#"{"id":3,"result":{"account":{"type":"chatgpt","planType":"free"}}}"#)
            }
            let type = scenario == "api-key" ? "apikey" : "chatgpt"
            let account = #"{"type":"\#(type)","planType":"promax","email":"private-fixture-email"}"#
            send(#"{"id":3,"result":{"account":\#(account)}}"#)
        case "read-error": send(#"{"id":2,"error":{"code":-1,"message":"private-fixture-error"}}"#)
        case "empty": send(#"{"id":2,"result":{"rateLimits":{}}}"#)
        case "invalid": send(#"{"id":2,"result":{"rateLimits":{"primary":false}}}"#)
        case "malformed": send("private-fixture-invalid-json")
        default: exit(2)
        }
    }
}
