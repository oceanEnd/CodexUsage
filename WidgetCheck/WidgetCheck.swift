import CoreServices
import Foundation

// The two commands below have small, bounded replies (one identifier at a time).
// A failed or timed-out query never counts as a missing registration.
private func run(_ path: String, _ arguments: [String]) -> String? {
    let task = Process(), output = Pipe(), done = DispatchSemaphore(value: 0)
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = arguments
    task.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    task.terminationHandler = { _ in done.signal() }
    do { try task.run() } catch { return nil }
    guard done.wait(timeout: .now() + 4) == .success else {
        if task.isRunning { task.terminate() }
        return nil
    }
    guard task.terminationStatus == 0 else { return nil }
    return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
}

struct WidgetCheck {
    let name, appID, widgetID: String
    let directory: URL
    var app: URL { directory.appendingPathComponent("\(name).app") }
    var widget: URL { app.appendingPathComponent("Contents/PlugIns/\(name)Widget.appex") }

    enum Status: String {
        case present, missing, disabled, otherSelection, unavailable, invalidBundle
        var retry: Bool { self == .missing || self == .unavailable }
    }

    // Use only PlugInKit's selected copy. Respect disabled, debug and superseded records.
    func parse(_ output: String?) -> Status {
        guard let reply = output?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .unavailable }
        if reply == "(no matches)" { return .missing }
        guard let line = reply.split(separator: "\n").first else { return .unavailable }
        let fields = line.split(separator: "\t")
        guard fields.count == 4, fields[0].contains(widgetID + "(") else { return .unavailable }
        switch line.first {
        case "-": return .disabled
        case "!", "=", "?": return .otherSelection
        default:
            guard line.hasPrefix(widgetID + "(") || line.hasPrefix("+") else { return .unavailable }
            return fields[3] == widget.path ? .present : .otherSelection
        }
    }

    private func validBundle() -> Bool {
        guard widget.resolvingSymlinksInPath().path == widget.path,
              Bundle(url: app)?.bundleIdentifier == appID,
              let plugin = Bundle(url: widget), plugin.bundleIdentifier == widgetID,
              let info = plugin.infoDictionary?["NSExtension"] as? [String: Any],
              info["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        else { return false }
        return run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) != nil
    }

    func check() -> Status {
        Self.repair(
            query: { parse(run("/usr/bin/pluginkit", ["-mv", "-i", widgetID])) },
            validate: validBundle,
            registerApp: { _ = LSRegisterURL(app as CFURL, true) },
            registerWidget: { _ = run("/usr/bin/pluginkit", ["-a", widget.path]) }
        )
    }

    // Recheck after signature validation in case login discovery caught up. An
    // accepted request alone does not mean the extension is available.
    static func repair(query: () -> Status, validate: () -> Bool,
                       registerApp: () -> Void, registerWidget: () -> Void) -> Status {
        let initial = query()
        guard initial == .missing else { return initial }
        guard validate() else { return .invalidBundle }
        let confirmed = query()
        guard confirmed == .missing else { return confirmed }
        registerApp()
        let refreshed = query()
        guard refreshed == .missing else { return refreshed }
        registerWidget()
        return query()
    }

    static func atLogin(check: () -> Status, wait: (TimeInterval) -> Void) -> Status {
        // The first successful result can precede a registry rebuild at login.
        let first = check()
        guard first == .present || first.retry else { return first }
        wait(6)
        let second = check()
        guard second.retry else { return second }
        wait(12)
        return check()
    }
}
