import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser
let target = WidgetCheck(name: "CodexUsage", appID: "com.yan.CodexUsage",
                         widgetID: "com.yan.CodexUsage.Widget",
                         directory: home.appendingPathComponent("Applications"))

// A development build must never change the installed widget's registration.
let expected = target.app.appendingPathComponent("Contents/Helpers/\(target.name)WidgetCheck")
guard Bundle.main.executableURL?.resolvingSymlinksInPath().path == expected.path else { exit(64) }

var history: [String] = []
let result = WidgetCheck.atLogin(check: {
    let status = target.check()
    history.append("\(ISO8601DateFormatter().string(from: Date()))  \(status.rawValue)")
    return status
}, wait: Thread.sleep(forTimeInterval:))

let report = home.appendingPathComponent("Library/Application Support/\(target.appID).widget-check/last-check.txt")
do {
    try (history.joined(separator: "\n") + "\n").write(to: report, atomically: true, encoding: .utf8)
} catch { exit(74) }
exit(result.retry || result == .invalidBundle ? 1 : 0)
